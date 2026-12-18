# @impl PUBLIC_MARKETING.previews
module MarketingHelper
  GITHUB_REPO_URL = "https://github.com/pavan-gaikwad/briofolk"
  CONTACT_EMAIL = "hello@briofolk.com"

  GUEST_INVITATION_TITLE = "Private project invitation · Briofolk"
  GUEST_INVITATION_DESCRIPTION = "Open your brief, share deliverables, or approve work from your private link."

  def briofolk_github_url = GITHUB_REPO_URL

  def briofolk_contact_email = CONTACT_EMAIL

  def briofolk_contact_mailto(subject: "Briofolk Inquiry")
    "mailto:#{CONTACT_EMAIL}?subject=#{ERB::Util.url_encode(subject)}"
  end

  LANDING_SCENES = [
    {
      key: "terraces",
      landscape: "briofolk-scene-terraces-landscape.jpg",
      portrait: "briofolk-scene-terraces-portrait.jpg",
      theme_light: "#d7982a",
      theme_dark: "#2d1f0a"
    },
    {
      key: "horizon",
      landscape: "briofolk-scene-horizon-landscape.jpg",
      portrait: "briofolk-scene-horizon-portrait.jpg",
      theme_light: "#6d919b",
      theme_dark: "#142a35"
    },
    {
      key: "woodland",
      landscape: "briofolk-scene-woodland-landscape.jpg",
      portrait: "briofolk-scene-woodland-portrait.jpg",
      theme_light: "#3a402c",
      theme_dark: "#181c13"
    },
    {
      key: "cove",
      landscape: "briofolk-scene-cove-landscape.jpg",
      portrait: "briofolk-scene-cove-portrait.jpg",
      theme_light: "#2d858c",
      theme_dark: "#123236"
    },
    {
      key: "shore",
      landscape: "briofolk-scene-shore-landscape.jpg",
      portrait: "briofolk-scene-shore-portrait.jpg",
      theme_light: "#58cfd8",
      theme_dark: "#163d44"
    },
    {
      key: "garden",
      landscape: "briofolk-scene-garden-landscape.jpg",
      portrait: "briofolk-scene-garden-portrait.jpg",
      theme_light: "#2e4d2b",
      theme_dark: "#152314"
    }
  ].freeze

  def pick_landing_scene(requested_key = nil)
    key = requested_key.to_s
    LANDING_SCENES.find { |scene| scene[:key] == key } || LANDING_SCENES.sample
  end

  def public_marketing_page?
    controller_path == "home" && %w[index pricing].include?(action_name)
  end

  def marketing_structured_data(canonical_url, title:, description:)
    website = {
      "@type" => "WebSite", "@id" => "#{root_url}#website",
      name: "Briofolk", url: root_url
    }

    graph = if action_name == "index"
      [
        website,
        { "@type" => "SoftwareApplication", name: "Briofolk", url: canonical_url,
          applicationCategory: "BusinessApplication", operatingSystem: "Web", description: description }
      ]
    else
      [ website, { "@type" => "WebPage", name: title, url: canonical_url,
                   description: description, isPartOf: { "@id" => website.fetch("@id") } } ]
    end

    # Turbo retains scripts from previous visits unless the head change triggers a reload.
    tag.script(json_escape({ "@context" => "https://schema.org", "@graph" => graph }.to_json).html_safe,
      type: "application/ld+json", data: { turbo_track: "reload" })
  end
end
