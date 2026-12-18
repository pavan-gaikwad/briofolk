require "application_system_test_case"

# @covers STUDIO_FOUNDATION.shell
# @covers PUBLIC_MARKETING.landing
class LandingTest < ApplicationSystemTestCase
  test "visitors explore the interactive Briofolk project card and fixed-position feature guide over the nature scene" do
    visit root_path
    assert_title "Source-available project management for agencies · Briofolk"
    assert_no_selector ".public-topbar"
    assert_no_selector ".site-footer"

    within ".pm-guide" do
      assert_selector ".pm-guide-icon svg"
      assert_no_text(/\bGuide\b/i)
      assert_selector ".pm-guide-step-count", text: "1 / 5"
      assert_selector "mark", text: "source-available workspace"
    end

    guide_rect = page.evaluate_script("(() => { const r = document.querySelector('.pm-guide').getBoundingClientRect(); return [Math.round(r.top), Math.round(r.bottom)]; })()")

    within ".landing-letter" do
      assert_selector ".wordmark", text: "briofolk"
      assert_selector ".wordmark img[src='/briofolk-mark.svg']"
      assert_link "Sign in", href: new_session_path
      assert_selector "h1", text: "Briofolk"
      assert_selector ".pm-progress-pill", text: "1 / 4 done"
      assert_no_text(/Claude|ChatGPT|MCP|upcoming|planned|shipping next|being finalized/i)

      first(".pm-task-row:not(.is-done) .pm-check").click
      assert_selector ".pm-progress-pill", text: "2 / 4 done"

      first(".pm-assignee").click
      assert_selector ".pm-assignee", text: "Maya · Freelancer"

      fill_in "Add a sample task", with: "Kick off Q1 campaign"
      click_button "Add"
      assert_text "Kick off Q1 campaign"
      assert_selector ".pm-progress-pill", text: "2 / 5 done"
    end
    assert_equal guide_rect, page.evaluate_script("(() => { const r = document.querySelector('.pm-guide').getBoundingClientRect(); return [Math.round(r.top), Math.round(r.bottom)]; })()")

    within ".pm-guide" do
      click_button "Next"
      assert_selector ".pm-guide-step-count", text: "2 / 5"
      assert_text "Private freelancer links at $0 per guest"
    end
    assert_equal guide_rect, page.evaluate_script("(() => { const r = document.querySelector('.pm-guide').getBoundingClientRect(); return [Math.round(r.top), Math.round(r.bottom)]; })()")
    within ".landing-letter" do
      assert_text "Agreed fee $2,400"
      assert_text "Studio budget hidden"
    end

    within ".pm-guide" do
      click_button "Next"
      assert_selector ".pm-guide-step-count", text: "3 / 5"
      assert_text "One-click client approvals"
    end
    assert_equal guide_rect, page.evaluate_script("(() => { const r = document.querySelector('.pm-guide').getBoundingClientRect(); return [Math.round(r.top), Math.round(r.bottom)]; })()")
    within ".landing-letter" do
      click_button "Approve"
      assert_text "Approved"
      assert_text "Decision logged for the studio"
    end

    within ".pm-guide" do
      click_button "Next"
      assert_selector ".pm-guide-step-count", text: "4 / 5"
      assert_text "Private budgets and margins"
    end
    assert_equal guide_rect, page.evaluate_script("(() => { const r = document.querySelector('.pm-guide').getBoundingClientRect(); return [Math.round(r.top), Math.round(r.bottom)]; })()")
    within ".landing-letter" do
      assert_selector ".pm-pulse-strip.is-spotlight"
    end

    within ".pm-guide" do
      click_button "Next"
      assert_selector ".pm-guide-step-count", text: "5 / 5"
      assert_text "Built for daily agency delivery"
      assert_button "Replay"
    end
    assert_equal guide_rect, page.evaluate_script("(() => { const r = document.querySelector('.pm-guide').getBoundingClientRect(); return [Math.round(r.top), Math.round(r.bottom)]; })()")
    within ".landing-letter" do
      assert_text "Reusable templates"
      assert_text "Task dependencies"
      assert_text "Scoped chat and @mentions"
      assert_text "Private projects"
      assert_text "Clients and people directory"
      assert_text "Files and studio search"
    end
    save_screenshot Rails.root.join("tmp/screenshots/landing-step5-features.png")

    within ".letter-actions" do
      assert_link "Self-host on GitHub", href: MarketingHelper::GITHUB_REPO_URL
      assert_link "Get in touch", href: "mailto:hello@briofolk.com?subject=Briofolk%20Inquiry"
      click_on "Hosted & Setup"
    end
    assert_current_path pricing_path

    visit root_path(view: "letter")
    assert_selector "h1", text: "Project management for your studio, your freelancers, and your clients."

    visit new_password_path
    assert page.evaluate_script("document.querySelector('.site-footer').getBoundingClientRect().bottom >= innerHeight - 1")
  end
end
