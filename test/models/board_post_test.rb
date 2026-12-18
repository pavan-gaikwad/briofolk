require "test_helper"

# @covers PROJECT_WORK.board
class BoardPostTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Board studio")
    @studio.memberships.create!(user: users(:two), role: "owner")
    @project = @studio.projects.create!(title: "Launch")
    @post = @project.board_posts.new(user: users(:one), title: "Outline", body: "Review")
  end

  test "required fields, lengths and category labels" do
    assert_equal "update", @post.category
    BoardPost::CATEGORIES.each do |key, label|
      @post.category = key
      assert_predicate @post, :valid?
      assert_equal label, @post.category_label
    end
    [ [ :title, "" ], [ :title, "t" * 141 ], [ :body, " " ], [ :body, "b" * 20_001 ],
      [ :category, "other" ], [ :visible_to_clients, nil ], [ :project, nil ], [ :user, nil ] ].each do |field, value|
      candidate = @post.dup
      candidate.public_send("#{field}=", value)
      assert_not candidate.valid?
      assert_includes candidate.errors.attribute_names, field
    end
    @post.assign_attributes(title: "t" * 140, body: "b" * 20_000)
    assert_predicate @post, :valid?
  end

  test "public identity editing rights project restriction and comment ownership" do
    @post.save!
    assert_match PublicId::PATTERN, @post.public_id
    assert_equal @post, BoardPost.locate_public(@project.board_posts, @post.to_param)
    assert @post.editable_by?(users(:one))
    assert @post.editable_by?(users(:two))
    assert_not @post.editable_by?(User.new)
    assert_not @post.editable_by?(nil)
    assert_not @project.destroy
    other = @studio.projects.create!(title: "Other")
    assert_not @post.comments.new(project: other, user: users(:two), body: "Wrong project").valid?
  end

  test "orders pinned first by pin time then recent updates and id" do
    @post.save!
    later = @post.dup.tap(&:save!)
    pinned = @post.dup.tap { |record| record.update!(pinned_at: 2.days.ago) }
    recent_pin = @post.dup.tap { |record| record.update!(pinned_at: 1.day.ago) }
    later.update_columns(updated_at: @post.updated_at)
    assert_predicate pinned, :pinned?
    assert_not_predicate later, :pinned?
    assert_equal [ recent_pin, pinned, later, @post ], @project.board_posts.ordered.to_a
  end

  test "client visibility fails closed and is permanent in either direction" do
    @post.visible_to_clients = true
    assert_not @post.valid?
    assert_includes @post.errors[:visible_to_clients], "is disabled in studio settings"
    @studio.update!(client_item_visibility_enabled: true)
    @post.save!
    assert_not @post.update(visible_to_clients: false)
    assert_includes @post.errors[:visible_to_clients], "cannot be changed after creation"
    internal = @project.board_posts.create!(title: "Team", body: "Internal", user: users(:one))
    assert_not internal.update(visible_to_clients: true)
  end

  test "legacy layout accepts exactly the original tab set" do
    layout = Project.default_layout
    layout["tabs"].reject! { |tab| tab["key"] == "board" }
    assert Project.valid_layout?(layout)
    layout["tabs"].last["key"] = "board"
    assert_not Project.valid_layout?(layout)
    layout["tabs"].last["key"] = "home"
    assert_not Project.valid_layout?(layout)
  end
end
