# frozen_string_literal: true

class CreateFacebookDataDeletionRequests < ActiveRecord::Migration[8.0]
  def change
    create_table :facebook_data_deletion_requests do |t|
      t.string :confirmation_code, null: false
      # Meta Platform Data: cleared once the request is finished, so it can be null.
      t.string :facebook_uid
      t.string :status, null: false, default: "pending"
      t.integer :user_id
      t.datetime :processed_at
      # Shown to the user on the status page when an admin declines the request.
      t.text :decline_reason
      t.timestamps
    end

    add_index :facebook_data_deletion_requests, :confirmation_code, unique: true
    add_index :facebook_data_deletion_requests, :facebook_uid
    add_index :facebook_data_deletion_requests, :status
  end
end
