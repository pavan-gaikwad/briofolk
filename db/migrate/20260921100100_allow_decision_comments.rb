class AllowDecisionComments < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :comments, name: "comments_supported_subject", expression: "commentable_type IN ('Task', 'Artifact')"
    add_check_constraint :comments, "commentable_type IN ('Task', 'Artifact', 'Decision')", name: "comments_supported_subject"
  end
end
