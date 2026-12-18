require "test_helper"

class ReusableWorkTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Repeat studio")
    @actor = users(:one)
    @studio.memberships.create!(user: @actor)
    Template.install_starters!
    @song = Template.find_by!(key: "song", studio_id: nil)
  end

  # @covers REUSABLE_WORK.library
  # @covers REUSABLE_WORK.context
  # @covers REUSABLE_WORK.starters
  test "capture allowlist and independent instances preserve private work" do
    assert_equal 20, Template.where(studio_id: nil).count
    assert_no_difference "Template.count" do
      Template.install_starters!
    end
    original = make(@song)
    original.update!(mission: "Private intention", tags_text: "Release, Studio")
    original.phases.first.update!(status: "active")
    original.money_entries.create!(title: "Private agreement", direction: "cost", committed_amount: 100, actor: @actor)
    original.tasks.create!(title: "Prepare session", status: "done")
    captured = Template.capture(original)
    captured.save!
    assert_equal %w[phases milestones deliverables tasks roles prompts fields budgets release_phases].sort, captured.structure.keys.sort
    assert_not captured.structure.to_json.include?("Private")
    copies = 3.times.map { make(captured) }
    captured.update!(phases_text: "New process")
    assert_equal "Writing", copies.first.phases.first.title
    assert_equal "New process", make(captured).phases.first.title
    copies.each do |copy|
      assert_equal "Prepare session", copy.tasks.first.title
      assert_equal "todo", copy.tasks.first.status
      assert_nil copy.mission
      assert_empty copy.money_entries
      assert_empty copy.engagements
      assert_empty copy.tags
      assert_equal "not_started", copy.phases.first.status
    end
    assert_not original.update(tags_text: "a, a")
    assert_not original.update(tags_text: Array.new(11) { |i| i }.join(","))
    assert_not original.update(tags_text: "x" * 41)
    original.reload
    assert_not original.update(context: original.context.merge("values" => { "Format" => "x" * 2001 }))
    original.reload
    assert_not original.update(release_managed_by_parent: true)
    assert_not captured.update(name: "")
    assert_not captured.update(name: "x" * 141)
    assert_not captured.update(description: "x" * 2001)
    assert_not captured.update(phases_text: (1..31).map(&:to_s).join("\n"))
  end

  # @covers REUSABLE_WORK.starters
  test "agency starters create projects with their documented work" do
    starters = {
      "retainer" => [ "Monthly Retainer", [ "Kickoff & priorities", "Production", "Client review", "Reporting & wrap" ], [ "Monthly plan approved", "Month closed" ], [ "Monthly deliverables", "Performance recap" ] ],
      "brand-identity" => [ "Brand Identity", [ "Discovery", "Strategy & moodboards", "Identity concepts", "Refinement", "Brand book & handoff" ], [ "Direction approved", "Final identity signed off" ], [ "Brand strategy deck", "Identity concepts", "Brand guidelines & asset kit" ] ],
      "web-build" => [ "Webflow / Shopify Build", [ "Discovery & sitemap", "Wireframes", "Visual design", "Development", "QA & launch" ], [ "Design approved", "Staging signed off", "Site live" ], [ "Sitemap & wireframes", "Design mockups", "Staging site", "Launch checklist" ] ],
      "content-sprint" => [ "Content Sprint", [ "Brief & calendar", "Drafting & design", "Client review", "Scheduling & publish" ], [ "Content calendar approved", "Batch scheduled" ], [ "Content calendar", "Creative & copy batch" ] ],
      "paid-media" => [ "Paid Media Campaign", [ "Audit & setup", "Ad creative & copy", "Launch & QA", "Optimization", "Reporting" ], [ "Creative approved", "Campaign live" ], [ "Media plan", "Ad creative variations", "Campaign report" ] ]
    }
    starters.each do |key, (name, phases, milestones, deliverables)|
      template = Template.find_by!(studio_id: nil, key: key, category: "Agency")
      assert_equal name, template.name
      project = make(template)
      assert_predicate project, :persisted?, project.errors.full_messages.join(", ")
      assert_equal phases, project.phases.pluck(:title)
      assert_equal milestones, project.milestones.order(:id).pluck(:title)
      assert_equal deliverables, project.deliverables.order(:id).pluck(:title)
      assert_empty project.context.fetch("release_phases")
    end
  end

  # @covers REUSABLE_WORK.starters
  test "reinstalling preserves edited starters and their existing projects" do
    template = Template.find_by!(studio_id: nil, key: "retainer")
    project = make(template)
    template.update!(phases_text: "Revised kickoff")
    assert_no_difference "Template.count" do
      Template.install_starters!
    end
    assert_equal "Revised kickoff", template.reload.phases_text
    assert_equal "Kickoff & priorities", project.reload.phases.first.title
  end

  # @covers REUSABLE_WORK.nesting
  test "nested creation release ownership rollback and reference limits" do
    child = @studio.templates.create!(key: "child", name: "Child", category: "Studio", structure: @song.structure.merge("phases" => [ "Make", "Launch" ], "release_phases" => [ "Launch" ]))
    parent = @studio.templates.create!(key: "parent", name: "Parent", category: "Studio", structure: @song.structure.merge("children" => [ recipe(child, 3) ]))
    tree = make(parent)
    assert tree.persisted?, tree.errors.full_messages.inspect
    assert_equal 3, tree.children.count
    assert_equal [ "Make" ], tree.children.first.phases.pluck(:title)
    assert tree.children.first.release_managed_by_parent?
    assert_not tree.children.first.update(parent: nil)
    assert tree.children.first.reload.update(parent: nil, release_managed_by_parent: false)
    assert_equal [ "Make" ], tree.children.first.phases.pluck(:title)
    assert_no_difference [ "Project.count", "Phase.count" ] do
      assert_not make(parent, title: "").persisted?
      child.update!(structure: child.structure.merge("children" => [ recipe(parent, 1) ]))
      assert_not make(parent).persisted?
      child.update!(structure: child.structure.merge("children" => []))
      parent.update!(structure: parent.structure.merge("children" => [ recipe(child, 10), recipe(child, 10), recipe(child, 10) ]))
      assert_not make(parent).persisted?
      parent.update!(structure: parent.structure.merge("children" => [ recipe(child, 1).merge("template_id" => -1) ]))
      assert_not make(parent).persisted?
    end
    [ -1, 11, 1.5 ].each do |count|
      assert_not parent.update(structure: parent.structure.merge("children" => [ recipe(child, count) ]))
    end
    assert_not parent.update(structure: parent.structure.merge("children" => [ recipe(child, 1).merge("title" => "") ]))
    chain = child
    4.times do |i|
      chain = @studio.templates.create!(key: "depth#{i}", name: "Nested", category: "Studio", structure: @song.structure.merge("children" => [ recipe(chain, 1) ]))
    end
    assert_no_difference "Project.count" do
      assert_not make(chain).persisted?
    end
  end

  private
    def recipe(template, count)
      { "template_id" => template.id, "count" => count, "title" => "Song", "release_managed_by_parent" => true }
    end

    def make(template, title: "New work")
      template.instantiate(studio: @studio, attributes: { title: title }, phase_names: template.phases_text, actor: @actor)
    end
end
