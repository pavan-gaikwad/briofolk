# @impl GUEST_COLLABORATION.sharing
class Artifact < ApplicationRecord
  include PublicId
  def public_label = label
  has_many :comments, as: :commentable, dependent: :destroy
  class Invalid < StandardError; end
  belongs_to :owner, polymorphic: true
  has_one_attached :file
  MAX_ATTACHMENTS = 10
  INLINE_PREVIEW_TYPES = %w[image/jpeg image/png image/webp image/gif application/pdf].freeze
  FILE_TYPES = {
    %w[docx] => %w[application/vnd.openxmlformats-officedocument.wordprocessingml.document application/zip],
    %w[xlsx] => %w[application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/zip],
    %w[pptx] => %w[application/vnd.openxmlformats-officedocument.presentationml.presentation application/zip],
    %w[csv] => %w[text/csv text/plain application/octet-stream],
    %w[md markdown] => %w[text/markdown text/plain application/octet-stream],
    %w[rtf] => %w[application/rtf text/rtf text/plain],
    %w[heic heif] => %w[image/heic image/heif application/octet-stream],
    %w[key pages numbers] => %w[application/vnd.apple.keynote application/vnd.apple.pages application/vnd.apple.numbers application/zip application/octet-stream],
    %w[pdf] => %w[application/pdf],
    %w[txt] => %w[text/plain application/octet-stream],
    %w[jpg jpeg] => %w[image/jpeg],
    %w[png] => %w[image/png],
    %w[webp] => %w[image/webp],
    %w[gif] => %w[image/gif],
    %w[tif tiff] => %w[image/tiff],
    %w[wav] => %w[audio/wav audio/x-wav audio/wave audio/vnd.wave],
    %w[aif aiff] => %w[audio/aiff audio/x-aiff application/octet-stream],
    %w[flac] => %w[audio/flac audio/x-flac application/octet-stream],
    %w[mp3] => %w[audio/mpeg],
    %w[m4a] => %w[audio/mp4 audio/x-m4a],
    %w[aac] => %w[audio/aac audio/x-hx-aac-adts],
    %w[ogg] => %w[audio/ogg application/ogg],
    %w[psd] => %w[image/vnd.adobe.photoshop application/x-photoshop application/octet-stream],
    %w[ai eps] => %w[application/postscript application/illustrator application/pdf application/octet-stream],
    %w[fig] => %w[application/x-figma application/figma application/x-xfig application/octet-stream application/zip],
    %w[sketch] => %w[application/x-sketch application/octet-stream application/zip],
    %w[mp4] => %w[video/mp4],
    %w[mov] => %w[video/quicktime],
    %w[zip] => %w[application/zip application/x-zip-compressed]
  }.freeze
  ACCEPT = FILE_TYPES.keys.flatten.map { |extension| ".#{extension}" }.join(",").freeze
  MAX_BYTES = Integer(ENV.fetch("STUDIOOS_UPLOAD_LIMIT_BYTES", 500.megabytes.to_s))
  validate do
    errors.add(:base, "Choose a file or an HTTPS link") unless file.attached? ^ url.present?
    if url.present?
      uri = URI.parse(url) rescue nil
      errors.add(:url, "must be an HTTPS link") unless url.length <= 2000 && uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil?
    end
  end

  validate on: :create do
    if visible_to_clients? && !(owner.is_a?(Project) && owner.studio.client_item_visibility_enabled?)
      errors.add(:visible_to_clients, "requires a project with client visibility enabled")
    end
  end
  validate on: :update do
    errors.add(:visible_to_clients, "cannot be changed after creation") if will_save_change_to_visible_to_clients?
  end

  def previewable?
    file.attached? && INLINE_PREVIEW_TYPES.include?(file.content_type)
  end

  def label
    file.attached? ? file.filename.to_s : url
  end

  def project
    owner.is_a?(Project) ? owner : owner.project
  end

  def visible_to_guest?(guest)
    case owner
    when Project then guest.client_items_visible? && visible_to_clients? && guest.projects.exists?(owner.id)
    when BoardPost then guest.client_items_visible? && owner.visible_to_clients? && guest.projects.exists?(owner.project_id)
    when Engagement then owner.id == guest.id
    when Message then owner.conversation.engagement_id == guest.id || (owner.conversation.project_chat? && guest.projects.exists?(owner.conversation.project_id))
    when Submission then guest.deliverables.exists?(owner.deliverable_id)
    else false
    end
  end

  # Files are written before the work transaction; callers clean them up if that transaction fails.
  def self.prepare!(files:, links:)
    uploads = Array(files).reject(&:blank?)
    urls = links.to_s.lines.map(&:strip).reject(&:blank?)
    raise Invalid, "Include up to #{MAX_ATTACHMENTS} files or links" if uploads.size + urls.size > MAX_ATTACHMENTS
    artifacts = []
    begin
      urls.each do |url|
        item = new(url: url)
        item.valid?
        raise Invalid, item.errors.full_messages.excluding("Owner must exist").to_sentence if item.errors.attribute_names.any? { |field| field != :owner }
        artifacts << item
      end
      uploads.each do |upload|
        raise Invalid, "Choose a supported file within #{MAX_BYTES / 1.megabyte} MB" unless upload.is_a?(ActionDispatch::Http::UploadedFile) && upload.size.between?(1, MAX_BYTES)
        extension = File.extname(upload.original_filename).delete_prefix(".").downcase
        allowed = FILE_TYPES.find { |extensions, _| extensions.include?(extension) }&.last
        # Inspect bytes without trusting the browser's declared type or filename.
        detected = Marcel::MimeType.for(upload.tempfile)
        type = Marcel::MimeType.for(upload.tempfile, name: upload.original_filename)
        raise Invalid, "This file type is not supported" unless allowed&.include?(detected) && allowed.include?(type)
        blob = ActiveStorage::Blob.new(filename: upload.original_filename, content_type: type)
        begin
          blob.upload(upload.tempfile, identify: false)
          blob.save!
        rescue StandardError
          blob.delete
          blob.destroy if blob.persisted?
          raise
        end
        item = new
        item.file.attach(blob)
        artifacts << item
      end
      artifacts
    rescue StandardError
      cleanup(artifacts)
      raise
    end
  end

  def self.cleanup(artifacts)
    artifacts.each { |item| item.file.blob.purge if item.file.attached? && !item.persisted? }
  end
end
