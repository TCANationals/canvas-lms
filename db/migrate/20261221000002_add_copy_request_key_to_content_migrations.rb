# frozen_string_literal: true

class AddCopyRequestKeyToContentMigrations < ActiveRecord::Migration[8.0]
  tag :predeploy

  def change
    add_column :content_migrations, :copy_request_key, :string, limit: 128
    add_index :content_migrations,
              %i[context_type context_id user_id source_course_id copy_request_key],
              unique: true,
              where: "copy_request_key IS NOT NULL",
              name: "index_content_migrations_on_copy_request"
  end
end
