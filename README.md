# discourse-facebook-data-deletion

A Discourse plugin that handles Meta's
[Data Deletion Request Callback](https://developers.facebook.com/docs/development/create-an-app/app-dashboard/data-deletion-callback)
for forums that offer Facebook login.

When someone removes your Facebook app and asks for their data to be deleted, Meta sends a request
to your forum. This plugin verifies the request, anonymizes the linked forum account, and gives the
person a status page where they can check the result.

## Requirements

- Discourse `2026.11.0-latest` or newer.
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
4. In your app's settings on the [Meta developer dashboard](https://developers.facebook.com/apps/),
   set the **Data Deletion Callback URL** to:

   ```text
   https://<your-forum>/facebook/data-deletion-request
   ```

## What happens to a request

Meta sends a signed request to `POST /facebook/data-deletion-request`. The plugin checks the signature,
stores the request, and replies with a confirmation code and a status URL, which Meta passes on to
the person. The deletion itself runs in a background job a few seconds later.

The job looks for a forum account with a Facebook login matching the request:

| Situation | What the plugin does | Status |
| --- | --- | --- |
| A regular account is linked | Anonymizes the account | `completed` |
| A staff account (admin or moderator) is linked | Changes nothing and alerts the admins (see [Requests that need review](#requests-that-need-review)) | `needs_review` |
| No account is linked | Nothing to delete. A leftover Facebook login without an account is removed. | `not_found` |
| An admin kept the account after review | Nothing is deleted, and the admin's reason is shown to the person | `declined` |

The person can follow the request at `https://<your-forum>/facebook/data-deletion-request/<confirmation code>`.
The page needs no login and shows a short explanation of the current status.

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

Staff accounts are never changed automatically. When a request for one arrives:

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

## Privacy

- Requests are stored in the `facebook_data_deletion_requests` table.
- The Facebook user ID is Meta Platform Data, so the plugin clears it from the request as soon as
  the request is finished (`completed`, `not_found` or `declined`). Requests waiting for review keep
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

The response contains the status URL. To test the `completed` and `needs_review` cases, first link a
forum account to the Facebook user ID in `bin/rails c`:

```ruby
UserAssociatedAccount.create!(provider_name: "facebook", provider_uid: "1234567890", user: User.find_by(username: "someone"))
```

## License

MIT. See [LICENSE](LICENSE).
