# discourse-facebook-data-deletion

A Discourse plugin that handles Meta's
[Data Deletion Request Callback](https://developers.facebook.com/docs/development/create-an-app/app-dashboard/data-deletion-callback)
for forums that offer Facebook login.

When someone removes your Facebook app and asks for their data to be deleted, Meta sends a request
to your forum. This plugin verifies the request, removes the person's Facebook data from the linked
forum account, and gives the person a status page where they can check the result. If Facebook was
the only way to log in to the account, the account is anonymized.

## Requirements

- Discourse `2026.10.0` or newer.
- Facebook login already set up on the forum (`enable_facebook_logins`, `facebook_app_id` and
  `facebook_app_secret`). The plugin verifies Meta's requests with `facebook_app_secret`.

## Installation

1. Install the plugin by following Discourse's
   [Install plugins on a self-hosted site](https://meta.discourse.org/t/install-plugins-in-discourse/19157)
   guide, using this repository's URL:
   `https://github.com/algoriddim/discourse-facebook-data-deletion.git`
2. Rebuild the container with `./launcher rebuild app`. This also creates the plugin's database table.
3. In **Admin → Settings**, enable `facebook_data_deletion_enabled`. It can't be turned on while
   `facebook_app_secret` is empty.
4. On the [Meta developer dashboard](https://developers.facebook.com/apps/), open the app whose ID
   is in `facebook_app_id` and set its **Data Deletion Callback URL** to:

   ```text
   https://<your-forum>/facebook/data-deletion-request
   ```

   It has to be the same app the forum uses for Facebook login: Facebook user IDs differ from app
   to app, so requests from any other app would never match a forum account.

## What happens to a request

Meta sends a signed request to `POST /facebook/data-deletion-request`. The plugin checks the signature,
stores the request, and replies with a confirmation code and a status URL, which Meta passes on to
the person. The deletion itself runs in a background job a few seconds later.

The job looks for a forum account with a Facebook login matching the request, and checks whether
the account can be logged in to without Facebook:

| Situation | What the plugin does | Status |
| --- | --- | --- |
| The account can be logged in to another way | Removes the Facebook login and the Facebook profile picture, and keeps the account (see [Removing the Facebook login](#removing-the-facebook-login)) | `facebook_login_removed` |
| Facebook is the only way to log in to a regular account | Anonymizes the account | `completed` |
| Facebook is the only way to log in to a staff account (admin or moderator) | Changes nothing and alerts the admins (see [Requests that need review](#requests-that-need-review)) | `needs_review` |
| No account is linked | Nothing to delete. A leftover Facebook login without an account is removed. | `not_found` |
| An admin kept the account after review | Nothing is deleted, and the admin's reason is shown to the person | `declined` |

These count as other ways to log in, as long as the site has them enabled:

- a password (`enable_local_logins`),
- a passkey (`enable_passkeys`),
- another login provider, such as Google or Apple.

Resetting the password by email doesn't count. Every account can do that, so if it counted, no account
would ever be anonymized.

The person can follow the request at `https://<your-forum>/facebook/data-deletion-request/<confirmation code>`.
The page needs no login and shows a short explanation of the current status.

### Removing the Facebook login

When the account can be logged in to another way, the plugin keeps it and removes what came from
Facebook:

- **Removed:** the Facebook login, which holds the Facebook user ID and the name, email address and
  picture URL Facebook sent, and the profile picture downloaded from Facebook. If that picture was the
  account's avatar, the account gets the default avatar.
- **Kept:** everything else, including the account's email address (even if it first came from
  Facebook, the account needs it and it is the person's own address), name, username, posts and other
  logins.

The bio, location and website aren't touched, because current Discourse doesn't fill them from
Facebook. Only an optional setting, off by default, did, and Discourse 2.0 (2018) removed it. Since
Discourse 2.2, Discourse asks Facebook for nothing but the name, email address and picture.

If your forum turned that setting on before Discourse 2.0, some bios, locations and websites may
still hold data from Facebook. The plugin can't tell those apart from what people typed in
themselves: when Discourse 2.2 moved the old Facebook data, it kept only the name and email address.
To check the setting, run this in the Rails console. `["t"]` means it was on. An empty result means
it was off when Discourse removed it, which usually means it was never turned on.

```ruby
DB.query_single("SELECT value FROM site_settings WHERE name = 'facebook_request_extra_profile_details'")
```

The plugin unlinks the Facebook profile picture from the account but doesn't delete the file itself.
Discourse's hourly `CleanUpUploads` job deletes it once nothing uses it, as long as `clean_up_uploads`
is on (the default). With S3 storage, Discourse first moves the file to the bucket's `tombstone/`
folder and deletes it after `purge_deleted_uploads_grace_period_days` (30 by default).

Staff accounts are handled the same way, without a review.

### What anonymizing an account does

The plugin uses Discourse's built-in anonymization, the same as **Admin → Users → Anonymize**:

- **Removed or replaced:** the username (becomes `anonXXXXXXXX`), name, email address, avatar,
  title, bio, location, website, profile and card backgrounds, and all linked logins (Facebook and
  any others). All sessions, API keys and two-factor methods are removed, and IP addresses are
  anonymized.
- **Kept:** the account's posts and topics, which now show the anonymous username.

Meta's [Platform Terms](https://developers.facebook.com/terms/dfc_platform_terms/) require deleting
the data you received from Facebook, which this covers. If your privacy policy promises more, such
as deleting posts, you have to do that separately.

## Requests that need review

Staff accounts are never anonymized automatically. When a request arrives for a staff account that
can only be logged in to with Facebook:

- the **admins group gets a private message** with the details and the commands below, and
- the **admin dashboard shows a warning** until every waiting request is handled.

Handle these requests on the server, inside the container (`./launcher enter app`):

```bash
# list the requests waiting for review
rake facebook_data_deletion:needs_review

# delete: remove the account's staff rights, anonymize it and complete the request
rake "facebook_data_deletion:resolve[ID]"

# keep the account: decline the request with a reason, which the person sees on the status page
REASON="Explain why the data is kept" rake "facebook_data_deletion:decline[ID]"
```

Meta requires a justification whenever a deletion is refused, so `decline` only works with a reason.

## Requests that are stuck

A request is processed a few seconds after it arrives. If it is still `pending` an hour later, the
background job failed, and the **admin dashboard shows a warning**. Inside the container:

```bash
# list the stuck requests
rake facebook_data_deletion:stuck

# process one again in the foreground, which shows the error if it fails again
rake "facebook_data_deletion:retry[ID]"
```

## Privacy

- Requests are stored in the `facebook_data_deletion_requests` table.
- The Facebook user ID is Meta Platform Data, so the plugin clears it from the request as soon as
  the request is finished (`completed`, `facebook_login_removed`, `not_found` or `declined`). Requests waiting for review keep
  it until an admin handles them.
- The Facebook user ID never appears in the log or in the admin message. Each processed request is
  logged as `[facebook-data-deletion] deletion_request_id=... user_id=... status=...`.
- The confirmation code and status are kept, so the status page keeps working.

## Testing with a real Facebook account

1. Log in to the forum with a test Facebook account.
2. On Facebook, open **Settings & Privacy → Settings → Apps and Websites**, remove your app and
   send a deletion request.
3. Open the status link Facebook shows you. After a few seconds it should say the data was deleted,
   and the forum account should be anonymized.
4. Repeat with another test account that also has a password on the forum. This time the status page
   should say the account was kept, and the account should still work with its password but no longer
   show a Facebook login or the Facebook profile picture.

Meta has to reach your forum over HTTPS, so do this on a staging forum or through a tunnel.

## Development

In a [Discourse development environment](https://meta.discourse.org/t/install-discourse-on-macos-for-development/15772):

```bash
cd /path/to/discourse
ln -s /path/to/discourse-facebook-data-deletion plugins/
LOAD_PLUGINS=1 bin/rake db:migrate
LOAD_PLUGINS=1 RAILS_ENV=test bin/rake db:migrate
LOAD_PLUGINS=1 bin/rspec plugins/discourse-facebook-data-deletion/spec
```

To send a test request to a running dev server, enable the plugin and build a `signed_request`
with the `facebook_app_secret` you set locally (it must be lowercase hex):

```bash
SECRET=0123456789abcdef
FB_USER_ID=1234567890
PAYLOAD=$(printf '{"algorithm":"HMAC-SHA256","user_id":"%s","issued_at":%s}' "$FB_USER_ID" "$(date +%s)" | base64 | tr '+/' '-_' | tr -d '=\n')
SIG=$(printf '%s' "$PAYLOAD" | openssl dgst -sha256 -hmac "$SECRET" -binary | base64 | tr '+/' '-_' | tr -d '=\n')
curl -X POST http://localhost:3000/facebook/data-deletion-request --data-urlencode "signed_request=$SIG.$PAYLOAD"
```

The response contains the status URL. To test the other cases, first link a forum account to the
Facebook user ID in `bin/rails c`:

```ruby
UserAssociatedAccount.create!(provider_name: "facebook", provider_uid: "1234567890", user: User.find_by(username: "someone"))
```

An account with a password ends as `facebook_login_removed`. To get `completed` (or `needs_review`
for a staff account), remove the password first with `User.find_by(username: "someone").user_password.destroy!`.

## License

MIT. See [LICENSE](LICENSE).
