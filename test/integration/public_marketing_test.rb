require "test_helper"

# @covers PUBLIC_MARKETING.previews
class PublicMarketingTest < ActionDispatch::IntegrationTest
  test "home and pricing emit canonical and social metadata and structured data" do
    host! "briofolk.com"
    https!
    pages = {
      root_path => [ "Source-available project management for agencies · Briofolk", %w[WebSite SoftwareApplication] ],
      pricing_path => [ "Self-Host and Managed Hosting · Briofolk", %w[WebSite WebPage] ]
    }

    pages.each do |path, (title, types)|
      get path, params: { utm_source: "example" }
      assert_response :success
      canonical = "https://briofolk.com#{path}"
      assert_select "head title", title
      assert_select 'head meta[name="robots"][content="index, follow"]', count: 1
      assert_select "head link[rel='canonical'][href='#{canonical}']", count: 1
      assert_select "head meta[property='og:url'][content='#{canonical}']", count: 1
      assert_select "head link[rel='apple-touch-icon'][sizes='180x180'][href='/icon.png']", count: 1
      description = css_select("head meta[name='description']").sole["content"]
      assert_predicate description, :present?
      assert_social_tags(title, description, "https://briofolk.com/og-card.png")
      data = JSON.parse(css_select('script[type="application/ld+json"]').sole.content)
      assert_equal "https://schema.org", data.fetch("@context")
      assert_equal types, data.fetch("@graph").pluck("@type")
      assert_equal canonical, data.fetch("@graph").second.fetch("url")
    end
  end

  test "the invitation and its unavailable page never include private values in the head" do
    studio = Studio.create!(name: "Confidential Studio Name")
    client = studio.clients.create!(name: "Confidential Client Name")
    project = studio.projects.create!(title: "Confidential Project Title", client: client)
    person = studio.people.create!(name: "Confidential Guest Name", email_address: "secret-guest@example.test")
    engagement = project.engagements.create!(person: person, role: "Confidential Guest Role", agreed_amount: "9182.37", access_until: 7.days.from_now)
    token = engagement.issue!
    private_values = [ studio.name, client.name, project.title, person.name, person.email_address, engagement.role, "9182.37", token ]

    get guest_invitation_path(token: token)
    assert_response :success
    assert_select "main", text: /Confidential Project Title/
    assert_private_invitation_head(private_values)

    engagement.update!(invite_expires_at: 1.second.ago)
    get guest_invitation_path(token: token)
    assert_response :not_found
    assert_private_invitation_head(private_values)

    invalid_token = "invalid-invitation-token"
    get guest_invitation_path(token: invalid_token)
    assert_response :not_found
    assert_private_invitation_head(private_values + [ invalid_token ])
  end

  test "guest rooms use a generic title and workspace pages opt out of indexing" do
    studio = Studio.create!(name: "Private Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Private Project")
    person = studio.people.create!(name: "Private Guest", email_address: "private@example.test")
    engagement = project.engagements.create!(person: person, role: "Private Role", access_until: 7.days.from_now)

    post guest_invitation_path, params: { token: engagement.issue! }
    assert_redirected_to guest_room_path
    follow_redirect!
    assert_select "head title", "Private guest room · Briofolk"
    assert_select 'head meta[name="robots"][content="noindex, nofollow"]', count: 1
    assert_select "head meta[property^='og:'], head meta[name^='twitter:']", count: 0
    assert_select "main h1", engagement.role
    assert_select "footer.site-footer a[href='/?ref=guest_room']", text: "Hosted on Briofolk"

    sign_in_as users(:one)
    get root_path
    assert_response :redirect
    get studio_path(studio)
    assert_response :success
    assert_select 'head meta[name="robots"][content="noindex, nofollow"]', count: 1
    assert_select "head link[rel='canonical'], head meta[property^='og:']", count: 0
  end

  test "both social images are 1200 by 630 PNGs" do
    %w[og-card.png og-guest-card.png].each do |filename|
      header = Rails.root.join("public", filename).binread(24)
      assert_equal "\x89PNG\r\n\x1a\n".b, header.byteslice(0, 8)
      assert_equal "IHDR", header.byteslice(12, 4)
      assert_equal [ 1200, 630 ], header.byteslice(16, 8).unpack("NN")
    end
  end

test "landing randomly applies illustrated nature scenes and supports every scene asset" do
  expected_keys = MarketingHelper::LANDING_SCENES.pluck(:key)
  assert_equal %w[terraces horizon woodland cove shore garden], expected_keys

  MarketingHelper::LANDING_SCENES.each do |scene|
    get root_path, params: { scene: scene.fetch(:key) }
    assert_response :success
    assert_select "body.landing-scene[data-scene='#{scene.fetch(:key)}']", count: 1
    assert_select ".landing[data-scene='#{scene.fetch(:key)}'] picture.landing-backdrop source[srcset*='briofolk-scene-#{scene.fetch(:key)}-portrait']", count: 1
    assert_select ".landing[data-scene='#{scene.fetch(:key)}'] picture.landing-backdrop img[src*='briofolk-scene-#{scene.fetch(:key)}-landscape']", count: 1
    assert_select "head meta[name='theme-color'][media='(prefers-color-scheme: light)'][content='#{scene.fetch(:theme_light)}']", count: 1
    assert_select "head meta[name='theme-color'][media='(prefers-color-scheme: dark)'][content='#{scene.fetch(:theme_dark)}']", count: 1
  end

  observed = Array.new(36) do
    get root_path
    assert_response :success
    css_select(".landing").sole["data-scene"]
  end.uniq

  assert_operator observed.size, :>, 1
  assert_empty observed - expected_keys
end

  private
    def assert_private_invitation_head(private_values)
      title = "Private project invitation · Briofolk"
      description = "Open your brief, share deliverables, or approve work from your private link."
      assert_select "head title", title
      assert_select 'head meta[name="robots"][content="noindex, nofollow"]', count: 1
      assert_social_tags(title, description, "http://www.example.com/og-guest-card.png")
      assert_select 'head link[rel="canonical"], head meta[property="og:url"]', count: 0
      head = css_select("head").sole.to_html
      private_values.each { |value| assert_not_includes head, value }
    end

    def assert_social_tags(title, description, image)
      og = {
        "site_name" => "Briofolk", "type" => "website", "title" => title,
        "description" => description, "image" => image, "image:type" => "image/png",
        "image:width" => "1200", "image:height" => "630"
      }
      twitter = { "card" => "summary_large_image", "title" => title, "description" => description, "image" => image }
      og.each { |name, value| assert_equal value, css_select("head meta[property='og:#{name}']").sole["content"] }
      twitter.each { |name, value| assert_equal value, css_select("head meta[name='twitter:#{name}']").sole["content"] }
      alt = css_select("head meta[property='og:image:alt']").sole["content"]
      assert_predicate alt, :present?
      assert_equal alt, css_select("head meta[name='twitter:image:alt']").sole["content"]
    end
end
