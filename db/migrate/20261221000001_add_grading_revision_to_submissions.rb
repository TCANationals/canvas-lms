# frozen_string_literal: true

class AddGradingRevisionToSubmissions < ActiveRecord::Migration[8.0]
  tag :predeploy

  def change
    add_column :submissions, :grading_revision, :string, limit: 32, null: false, default: "0"
  end
end
