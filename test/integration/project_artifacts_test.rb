require "test_helper"

class ProjectArtifactsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Files studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Campaign")
    sign_in_as users(:one)
  end

  teardown do
    ActiveStorage::Blob.find_each { |blob| blob.delete }
  end

  test "upload link download preview and remove project artifacts" do
    get studio_project_artifacts_path(@studio, @project)
    assert_response :success
    assert_select "p", text: /No files or links yet/
    file = Rack::Test::UploadedFile.new(StringIO.new("Project draft"), "text/plain", original_filename: "draft.txt")
    assert_difference "Artifact.count", 2 do
      post studio_project_artifacts_path(@studio, @project), params: { files: [ file ], links: "https://drive.google.com/file/d/example/view" }
    end
    follow_redirect!
    assert_response :success
    assert_select "a[href='https://drive.google.com/file/d/example/view'][rel='noopener noreferrer']"
    artifact = @project.artifacts.detect { |item| item.file.attached? }
    get artifact_path(artifact)
    assert_response :success
    assert_equal "Project draft", response.body
    assert_includes response.headers["Content-Disposition"], "attachment"
    get studio_project_path(@studio, @project)
    assert_select ".overview-files", text: /2 items/
    assert_select ".overview-files", text: /draft.txt/
    assert_difference "Artifact.count", -1 do
      delete studio_project_artifact_path(@studio, @project, artifact)
      assert_response :see_other
    end
    get artifact_path(artifact)
    assert_response :not_found
  end

  # @covers PROJECT_WORK.home
  test "home update and artifact composers return to the daily workbench" do
    get studio_project_path(@studio, @project)
    assert_select ".overview-conversations textarea[name=body]"
    assert_select ".overview-files input[type=file]"
    conversation = Conversation.group_for(@project)
    post message_studio_project_conversation_path(@studio, @project, conversation), params: { body: "Ready for the next mix", return_to: "project_home" }
    assert_redirected_to studio_project_path(@studio, @project)
    post studio_project_artifacts_path(@studio, @project), params: { links: "https://example.com/mix", return_to: "project_home" }
    assert_redirected_to studio_project_path(@studio, @project)
    follow_redirect!
    assert_select ".overview-conversations", text: /Ready for the next mix/
    assert_select ".overview-files a[href='https://example.com/mix']"
  end

  test "reject empty invalid and excessive uploads without storing artifacts" do
    [ {}, { links: "javascript:alert(1)" }, { links: "http://example.com" }, { links: ([ "https://example.com" ] * 11).join("\n") },
      { files: [ Rack::Test::UploadedFile.new(StringIO.new("<script>alert(1)</script>"), "text/html", original_filename: "bad.html") ] }
    ].each do |attributes|
      assert_no_difference [ "Artifact.count", "ActiveStorage::Blob.count" ] do
        post studio_project_artifacts_path(@studio, @project), params: attributes
        assert_response :unprocessable_entity
      end
    end
  end

  test "project writes and file downloads respect studio and guest boundaries" do
    file = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.7\nPrivate draft"), "application/pdf", original_filename: "private.pdf")
    post studio_project_artifacts_path(@studio, @project), params: { files: [ file ] }
    artifact = @project.artifacts.last
    sibling = @studio.projects.create!(title: "Sibling")
    delete studio_project_artifact_path(@studio, sibling, artifact)
    assert_response :not_found
    person = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = @project.engagements.create!(person: person, role: "Reviewer", access_until: 1.day.from_now)
    guest = open_session
    guest.post guest_invitation_path, params: { token: engagement.issue! }
    guest.get artifact_path(artifact)
    assert_equal 404, guest.response.status
    guest.get artifact_path(artifact, disposition: "inline")
    assert_equal 404, guest.response.status
    post reference_studio_project_engagement_path(@studio, @project, engagement), params: { files: [ uploaded_file("shared.pdf", "%PDF-1.7\nShared") ] }
    assert_response :redirect
    guest.get artifact_path(engagement.artifacts.last, disposition: "inline")
    assert_equal 200, guest.response.status
    assert_match(/\Ainline;/, guest.response.headers["Content-Disposition"])
    guest.post studio_project_artifacts_path(@studio, @project), params: { links: "https://example.com" }
    assert_equal 302, guest.response.status
    sign_in_as users(:two)
    get studio_project_artifacts_path(@studio, @project)
    assert_response :not_found
    post studio_project_artifacts_path(@studio, @project), params: { links: "https://example.com" }
    assert_response :not_found
    delete studio_project_artifact_path(@studio, @project, artifact)
    assert_response :not_found
    get artifact_path(artifact)
    assert_response :not_found
    get artifact_path(artifact, disposition: "inline")
    assert_response :not_found
  end

  # @covers GUEST_COLLABORATION.sharing
  test "creative formats retain safe private attachment downloads" do
    samples = {
      "master.flac" => "fLaC" + "\0" * 40,
      "stem.aiff" => "FORM" + [ 32 ].pack("N") + "AIFF" + "\0" * 32,
      "source.psd" => "8BPS" + [ 1 ].pack("n") + "\0" * 30,
      "layout.fig" => "fig-kiwi" + "\0" * 32,
      "layout.sketch" => "PK\x03\x04" + "\0" * 32,
      "source.ai" => "%PDF-1.7\ncreative source",
      "drawing.eps" => "%!PS-Adobe-3.0 EPSF-3.0\n",
      "sound.ogg" => "OggS" + "\0" * 32
    }
    samples.each do |name, content|
      upload = Rack::Test::UploadedFile.new(StringIO.new(content), "application/octet-stream", original_filename: name)
      assert_difference "Artifact.count", 1, name do
        post studio_project_artifacts_path(@studio, @project), params: { files: [ upload ] }
        assert_response :redirect
      end
      artifact = @project.artifacts.order(:id).last
      get artifact_path(artifact)
      assert_response :success
      assert_equal content.b, response.body.b
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      assert_equal "application/octet-stream", response.media_type
      assert_includes response.headers["Content-Disposition"], "attachment"
    end
  end

  # @covers GUEST_COLLABORATION.sharing
  test "ten agency files and links fit in one batch and agency files download safely" do
    package = "PK\x03\x04" + "\0" * 32
    samples = {
      "brief.docx" => package, "budget.xlsx" => package, "deck.pptx" => package,
      "clients.csv" => "name,studio\nAda,North", "notes.md" => "# Notes",
      "brief.rtf" => '{\rtf1 Brief}', "photo.heic" => "\0\0\0\x18ftypheic" + "\0" * 16,
      "photo.heif" => "\0\0\0\x18ftypmif1" + "\0" * 16, "notes.markdown" => "# Notes"
    }
    [ samples, { "slides.key" => package, "brief.pages" => package, "budget.numbers" => package } ].each do |batch|
      uploads = batch.map { |name, bytes| uploaded_file(name, bytes) }
      assert_difference "Artifact.count", batch.size + 1 do
        post studio_project_artifacts_path(@studio, @project), params: { files: uploads, links: "https://example.com/brief" }
        assert_response :redirect
      end
    end
    @project.artifacts.select { |artifact| artifact.file.attached? }.each do |artifact|
      get artifact_path(artifact)
      assert_attachment_download
      assert_equal samples.fetch(artifact.label, package).b, response.body.b
    end
  end

  # @covers GUEST_COLLABORATION.sharing
  test "only explicit previews of allowlisted content stream inline" do
    samples = { "image.png" => "\x89PNG\r\n\x1a\n".b, "draft.pdf" => "%PDF-1.7\n",
                "notes.txt" => "Notes", "brief.docx" => "PK\x03\x04" + "\0" * 32 }
    post studio_project_artifacts_path(@studio, @project), params: { files: samples.map { |name, bytes| uploaded_file(name, bytes) } }
    assert_response :redirect
    @project.artifacts.each do |artifact|
      preview_type = { "image.png" => "image/png", "draft.pdf" => "application/pdf" }[artifact.label]
      path = artifact_path(artifact, disposition: "inline")
      get studio_project_artifacts_path(@studio, @project)
      assert_select "a[href=?]", artifact_path(artifact)
      assert_select "a[href=?][target='_blank'][rel='noopener noreferrer'][data-turbo='false']", path, count: preview_type ? 1 : 0
      get path
      if preview_type
        assert_response :success
        assert_equal samples.fetch(artifact.label).b, response.body.b
        assert_equal preview_type, response.media_type
        assert_match(/\Ainline;/, response.headers["Content-Disposition"])
        assert_equal "sandbox; default-src 'none'; img-src 'self'; object-src 'self'", response.headers["Content-Security-Policy"]
        assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      else
        assert_attachment_download
      end
      get artifact_path(artifact)
      assert_attachment_download
      get artifact_path(artifact, disposition: "other")
      assert_attachment_download
    end
  end

  # @covers GUEST_COLLABORATION.sharing
  test "unsafe extensions and disguised active content are rejected" do
    { "bad.svg" => '<svg xmlns="http://www.w3.org/2000/svg"></svg>',
      "bad.html" => "<!DOCTYPE html><html>unsafe</html>", "bad.exe" => "MZ" + "\0" * 128,
      "bad.sh" => "#!/bin/sh\necho unsafe", "bad.js" => "alert(1)",
      "disguised.docx" => "<!DOCTYPE html><html>unsafe</html>",
      "disguised.fig" => "<!DOCTYPE html><html>unsafe</html>",
      "disguised.psd" => "MZ" + "\0" * 128 }.each do |name, content|
      assert_no_difference [ "Artifact.count", "ActiveStorage::Blob.count" ] do
        file = Rack::Test::UploadedFile.new(StringIO.new(content), "application/octet-stream", original_filename: name)
        post studio_project_artifacts_path(@studio, @project), params: { files: [ file ] }
        assert_response :unprocessable_entity
      end
    end
  end

  # @covers GUEST_COLLABORATION.sharing
  test "downloads enforce private project membership and missing disk files return 404" do
    post studio_project_artifacts_path(@studio, @project), params: { files: [ Rack::Test::UploadedFile.new(StringIO.new("secret"), "text/plain", original_filename: "secret.txt") ] }
    artifact = @project.artifacts.last
    @project.update_column(:visibility, "private")
    get artifact_path(artifact)
    assert_response :not_found
    get artifact_path(artifact, disposition: "inline")
    assert_response :not_found
    @project.project_memberships.create!(user: users(:one))
    get artifact_path(artifact)
    assert_response :success
    artifact.file.blob.delete
    get artifact_path(artifact)
    assert_response :not_found
  end

  # @covers GUEST_COLLABORATION.sharing
  test "disk downloads avoid download buffering and remote fallback requires chunks" do
    post studio_project_artifacts_path(@studio, @project), params: { files: [ Rack::Test::UploadedFile.new(StringIO.new("streamed draft"), "text/plain", original_filename: "draft.txt") ] }
    artifact = @project.artifacts.last
    service = artifact.file.blob.service
    original_download = service.method(:download)
    begin
      service.define_singleton_method(:download) { |*| raise "must not buffer disk files" }
      get artifact_path(artifact)
      assert_response :success
      assert_equal "streamed draft", response.body
      service.define_singleton_method(:is_a?) { |klass| klass == ActiveStorage::Service::DiskService ? false : super(klass) }
      service.define_singleton_method(:download) do |key, &block|
        raise "must download in chunks" unless block
        original_download.call(key, &block)
      end
      get artifact_path(artifact)
      assert_response :success
      assert_equal "streamed draft", response.body
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    ensure
      service.singleton_class.remove_method(:download)
      service.singleton_class.remove_method(:is_a?) if service.singleton_methods.include?(:is_a?)
    end
  end
  private
    def uploaded_file(name, bytes)
      Rack::Test::UploadedFile.new(StringIO.new(bytes), "application/octet-stream", original_filename: name)
    end

    def assert_attachment_download
      assert_response :success
      assert_equal "application/octet-stream", response.media_type
      assert_match(/\Aattachment;/, response.headers["Content-Disposition"])
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    end
end
