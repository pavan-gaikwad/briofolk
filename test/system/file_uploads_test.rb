require "application_system_test_case"

class FileUploadsTest < ApplicationSystemTestCase
  # @covers GUEST_COLLABORATION.sharing
  test "file sizes limits progress and redirect work in the upload form" do
    studio = Studio.create!(name: "Upload studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Masters")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit studio_project_artifacts_path(studio, project)
    assert_selector ".inline-file-composer"
    page.execute_script <<~JS
      const input = document.querySelector('#project-artifact-files');
      const transfer = new DataTransfer();
      for (let i = 0; i < 11; i++) transfer.items.add(new File(['draft'], `draft${i}.txt`));
      input.files = transfer.files;
      input.dispatchEvent(new Event('change', { bubbles: true }));
    JS
    assert_text "Choose up to 10 files or links."
    assert_text "draft0.txt · 5 bytes"
    page.execute_script <<~JS
      const input = document.querySelector('#project-artifact-files');
      input.closest('[data-controller]').dataset.maxBytes = '4';
      const transfer = new DataTransfer();
      transfer.items.add(new File(['draft'], 'master.txt'));
      input.files = transfer.files;
      input.dispatchEvent(new Event('change', { bubbles: true }));
    JS
    assert_text "Each file must be 4 bytes or smaller."
    page.execute_script <<~JS
      const input = document.querySelector('#project-artifact-files');
      input.closest('[data-controller]').dataset.maxBytes = '#{Artifact::MAX_BYTES}';
      input.dispatchEvent(new Event('change', { bubbles: true }));
      const send = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function(body) {
        this.upload.dispatchEvent(new ProgressEvent('progress', { lengthComputable: true, loaded: 45, total: 100 }));
        sessionStorage.setItem("observedUploadProgress", document.querySelector('[data-file-composer-target="status"]').textContent);
        return send.call(this, body);
      };
    JS
    page.execute_script("document.querySelector('#project-artifact-files').form.requestSubmit()")
    assert_selector ".file-rows a", text: "master.txt", exact_text: true
    assert_equal "Uploading 45%…", page.evaluate_script('sessionStorage.getItem("observedUploadProgress")')
    assert_equal "master.txt", project.artifacts.last.label
    assert_no_link "Preview"

    attach_file "project-artifact-files", Rails.root.join("public/icon.png"), make_visible: true
    click_button "Add to project"
    preview = window_opened_by { find_link("Preview", exact: true).click }
    begin
      within_window(preview) do
        assert_current_path artifact_path(project.artifacts.last, disposition: "inline")
        assert_selector "img"
      end
    ensure
      preview.close
    end
  end
  # @covers GUEST_COLLABORATION.sharing
  test "chat upload errors keep the draft and successful uploads reset it" do
    studio = Studio.create!(name: "Chat upload studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Stems")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit studio_project_conversations_path(studio, project)
    fill_in "Message", with: "Here is the source"
    page.execute_script <<~JS
      const input = document.querySelector('.chat-composer input[type="file"]');
      const transfer = new DataTransfer();
      transfer.items.add(new File(['<svg></svg>'], 'unsafe.svg'));
      input.files = transfer.files;
      input.dispatchEvent(new Event('change', { bubbles: true }));
    JS
    page.execute_script("document.querySelector('.chat-composer').requestSubmit()")
    assert_selector ".chat-status", text: "This file type is not supported"
    assert_field "Message", with: "Here is the source"
    assert_equal 1, page.evaluate_script("document.querySelector('.chat-composer input[type=file]').files.length")
    page.execute_script <<~JS
      const input = document.querySelector('.chat-composer input[type="file"]');
      const transfer = new DataTransfer();
      transfer.items.add(new File(['source notes'], 'source.txt'));
      input.files = transfer.files;
      input.dispatchEvent(new Event('change', { bubbles: true }));
    JS
    page.execute_script("document.querySelector('.chat-composer').requestSubmit()")
    assert_selector ".chat-message a", text: "source.txt"
    assert_field "Message", with: ""
    assert_equal 0, page.evaluate_script("document.querySelector('.chat-composer input[type=file]').files.length")
  end
end
