# frozen_string_literal: true

class CreateDocumentAnnotations < ActiveRecord::Migration[8.0]
  tag :predeploy

  def change
    create_table :document_annotation_contexts do |t|
      t.references :attachment, null: false, foreign_key: true
      t.references :submission, null: false, foreign_key: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }
      t.integer :submission_attempt
      t.timestamps
      t.index %i[submission_id attachment_id submission_attempt], unique: true, name: "document_attempt"
      t.index %i[submission_id attachment_id], unique: true, where: "submission_attempt IS NULL", name: "document_draft"
    end

    create_table :document_annotations do |t|
      t.references :document_annotation_context, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: true
      t.integer :page, null: false
      t.integer :x, null: false
      t.integer :y, null: false
      t.text :body, null: false
      t.timestamps
    end
  end
end
