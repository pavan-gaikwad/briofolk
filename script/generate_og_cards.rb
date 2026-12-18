# frozen_string_literal: true

# @impl PUBLIC_MARKETING.previews
require "base64"
require "pathname"
require "selenium-webdriver"
require "tmpdir"
require "uri"

root = Pathname.new(__dir__).join("..").expand_path
assets = root.join("public")
geist = URI::File.build(path: assets.join("fonts/Geist.woff2").to_s).to_s
serif = URI::File.build(path: assets.join("fonts/source-serif-latin.woff2").to_s).to_s
mark = URI::File.build(path: assets.join("briofolk-mark.svg").to_s).to_s
width = 1200
height = 630

cards = {
  "og-card.png" => {
    backdrop: "app/assets/images/briofolk-scene-terraces-landscape.jpg",
    headline: "Source-available project management for agencies.",
    paragraphs: [
      "Unlimited freelancers and clients at <mark>$0 per guest</mark>, with hidden studio margins and a built-in AI PM agent.",
      "Self-host free under FSL-1.1 with Docker Compose, or get in touch for managed hosting."
    ]
  },
  "og-guest-card.png" => {
    backdrop: "app/assets/images/briofolk-scene-cove-landscape.jpg",
    headline: "Private <mark>project invitation</mark>",
    paragraphs: [
      "You have been invited to a private project door on Briofolk.",
      "Open your brief, share deliverables, or approve work right in your browser."
    ]
  }
}

options = Selenium::WebDriver::Chrome::Options.new
options.add_argument("--headless=new")
options.add_argument("--disable-background-networking")
options.add_argument("--window-size=#{width},#{height}")
options.add_argument("--force-device-scale-factor=1")
browser = Selenium::WebDriver.for(:chrome, options: options)
begin
  browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
  Dir.mktmpdir("og-cards-", root.join("tmp")) do |dir|
    document = Pathname.new(dir).join("card.html")
    cards.each do |filename, card|
      backdrop = URI::File.build(path: root.join(card.fetch(:backdrop)).to_s).to_s
      body_html = card.fetch(:paragraphs).map { |text| "<p>#{text}</p>" }.join
      document.write(<<~HTML)
        <!doctype html>
        <html lang="en"><meta charset="utf-8">
        <style>
          @font-face { font-family: Geist; src: url(#{geist}) format('woff2'); font-weight: 100 900; }
          @font-face { font-family: 'Source Serif 4'; src: url(#{serif}) format('woff2'); font-weight: 400; }
          * { box-sizing: border-box; }
          body { position: relative; width: 1200px; height: 630px; margin: 0; display: grid; place-items: center;
            overflow: hidden; background: #2d858c; color: #222621; font: 20px/1.48 'Source Serif 4', Georgia, serif; }
          .bg { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: center 58%; }
          main { position: relative; z-index: 1; width: 640px; padding: 36px 44px 38px; border-radius: 20px;
            border: 1px solid rgba(34, 42, 34, 0.14);
            background: radial-gradient(125% 95% at 50% 0%, #fdfcf7 0%, #f9f5eb 64%, #f3ede0 100%);
            box-shadow: 0 28px 68px rgba(10, 34, 20, 0.28), 0 4px 14px rgba(10, 34, 20, 0.12), inset 0 1px 0 rgba(255, 255, 255, 0.92); }
          .brand { display: flex; align-items: center; gap: 9px; margin-bottom: 22px; font: 600 19px/1 Geist, sans-serif; letter-spacing: -.025em; color: #222621; }
          h1 { margin: 0; font: 400 32px/1.18 'Source Serif 4', Georgia, serif; letter-spacing: -.03em; color: #222621; }
          p { margin: 16px 0 0; color: #2d322c; letter-spacing: -.012em; }
          mark { position: relative; isolation: isolate; display: inline-block; padding-inline: .08em; color: #173f29; background: transparent; }
          mark::before { content: ''; position: absolute; z-index: -1; inset: .14em -.03em .04em;
            border-radius: .08em; background: #d6ecdf; transform: rotate(-1.6deg); }
        </style>
        <img class="bg" src="#{backdrop}" alt="">
        <main>
          <div class="brand"><img src="#{mark}" alt="" width="26" height="26"> briofolk</div>
          <h1>#{card.fetch(:headline)}</h1>
          #{body_html}
        </main>
        </html>
      HTML
      browser.navigate.to(URI::File.build(path: document.to_s).to_s)
      loaded = browser.execute_async_script(<<~JS)
        const done = arguments[0];
        document.fonts.ready.then(() => requestAnimationFrame(() => {
          done([...document.fonts].every(font => font.status === "loaded") &&
            [...document.images].every(img => img.complete && img.naturalWidth > 0));
        }));
      JS
      raise "Card fonts or images failed to load" unless loaded

      result = browser.execute_cdp("Page.captureScreenshot", format: "png", clip: { x: 0, y: 0, width: width, height: height, scale: 1 })
      png = Base64.strict_decode64(result.fetch("data"))
      raise "Invalid PNG dimensions for #{filename}" unless png.start_with?("\x89PNG\r\n\x1a\n".b) && png.byteslice(16, 8).unpack("NN") == [ width, height ]

      assets.join(filename).binwrite(png)
      puts "Wrote public/#{filename} (#{width}x#{height})"
    end
  end
ensure
  browser.quit
end
