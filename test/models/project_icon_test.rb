require "test_helper"

# @covers PROJECT_WORK.templates
class ProjectIconTest < ActiveSupport::TestCase
  test "template defaults and explicit icons survive population" do
    studio = Studio.create!(name: "Icon studio")
    Template.install_starters!
    expected = { "song" => "music", "podcast" => "microphone", "short-film" => "film-slate", "website" => "globe", "indie-app" => "code", "photoshoot" => "camera", "campaign" => "megaphone", "blank" => "folders",
      "brand-identity" => "sparkle", "web-build" => "globe", "paid-media" => "megaphone", "content-sprint" => "file-text", "retainer" => "folders" }
    expected.each do |key, glyph|
      template = Template.find_by!(key: key, studio_id: nil)
      assert_equal glyph, studio.projects.new(template: template).icon_name
    end
    agency_template = studio.templates.new(key: "custom", category: "Agency")
    assert_equal "megaphone", studio.projects.new(template: agency_template).icon_name
    template = Template.find_by!(key: "album", studio_id: nil)
    project = template.instantiate(studio: studio, attributes: { title: "Custom record", icon: "sparkle" }, phase_names: "", actor: users(:one))
    assert project.persisted?, project.errors.full_messages.join(", ")
    assert_equal "sparkle", project.reload.icon_name
    assert project.children.all? { |child| child.icon_name == "music" }
    project.icon = "not-an-icon"
    assert_not project.valid?
    project.icon = ""
    assert_equal "music", project.icon_name
  end

  test "every curated icon has bold and fill symbols" do
    sprite = Nokogiri::XML(Rails.root.join("app/assets/images/phosphor-icons.svg").read)
    assert_equal 12, Project::ICONS.size
    Project::ICONS.each_key do |key|
      %w[bold fill].each do |weight|
        symbol = sprite.at_xpath("//*[local-name()='symbol'][@id='#{key}-#{weight}']")
        assert symbol, "Missing #{key}-#{weight}"
        assert_equal "0 0 256 256", symbol["viewBox"]
      end
    end
  end
end
