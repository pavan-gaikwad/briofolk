class PmAgent::Tools::DraftBoardPost < PmAgent::Tools::Base
  describe "Draft an internal or client-visible message board post",
    { project_id: ID, title: STRING, body: STRING, category: choice(*BoardPost::CATEGORIES.keys), visible_to_clients: BOOL },
    %i[project_id title body]

  def call
    post = project.board_posts.build(args.slice(:title, :body, :category, :visible_to_clients).merge(user: user))
    validate!(post)
    confirmation("Publish client-visible post: #{post.title}", { project: item(project), body: post.body }) if post.visible_to_clients?
    post.save!
    result(post)
  end
end
