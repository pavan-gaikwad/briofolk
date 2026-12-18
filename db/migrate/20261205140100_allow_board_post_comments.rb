class AllowBoardPostComments < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :comments, name: "comments_supported_subject", expression: "commentable_type IN ('Task', 'Artifact', 'Decision')"
    add_check_constraint :comments, "commentable_type IN ('Task', 'Artifact', 'Decision', 'BoardPost')", name: "comments_supported_subject"
  end
end
