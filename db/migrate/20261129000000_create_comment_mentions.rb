class CreateCommentMentions < ActiveRecord::Migration[8.1]
  def change
    create_table :comment_mentions do |t|
      t.references :comment, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.datetime :read_at
      t.datetime :dismissed_at
      t.index [ :comment_id, :user_id ], unique: true
    end
  end
end
