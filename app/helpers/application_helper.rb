module ApplicationHelper
  # @impl PROJECT_WORK.structure
  def work_list_order(item)
    # The panel uses the same sortable key to place a replaced row in its list.
    task = item.is_a?(Task)
    format("%s/%d/%020d/%020d", item.target_on&.iso8601 || "undated", task ? 0 : 1, task ? item.position : 0, item.id)
  end

  def item_comments_path(item, **options)
    return studio_project_board_post_path(@studio, item.project, item, **options) if item.is_a?(BoardPost)
    return studio_project_decision_path(@studio, item.project, item, **options) if item.is_a?(Decision)
    key = item.is_a?(Task) ? :task_id : :artifact_id
    studio_project_comments_path(@studio, item.project, **{ key => item.id }, **options)
  end

  # @impl GUEST_COLLABORATION.sharing
  def artifact_preview_link(artifact)
    return unless artifact.previewable?

    link_to "Preview", artifact_path(artifact, disposition: "inline"), target: "_blank",
      rel: "noopener noreferrer", data: { turbo: false }, aria: { label: "Preview #{artifact.label}" }
  end

  def artifact_icon(artifact)
    return "link" unless artifact.file.attached?
    return "music" if %w[.wav .aif .aiff .flac .mp3 .m4a .aac .ogg].include?(File.extname(artifact.file.filename.to_s).downcase)
    case artifact.file.content_type
    when /\Aimage\// then "photo"
    when /\Aaudio\// then "music"
    when /\Avideo\// then "video"
    else "file-text"
    end
  end

  # @impl STUDIO_FOUNDATION.shell
  def icon(name)
    tag.svg(class: "icon", width: 20, height: 20, viewBox: "0 0 256 256", fill: "currentColor", "aria-hidden": true, focusable: false) do
      safe_join([
        tag.use(class: "icon-bold", href: "#{asset_path('phosphor-icons.svg')}##{name}-bold"),
        tag.use(class: "icon-fill", href: "#{asset_path('phosphor-icons.svg')}##{name}-fill")
      ])
    end
  end

  def icon_label(name, label, compact: false)
    safe_join([ icon(name), tag.span(label, class: compact ? "sr-only" : nil) ])
  end

  # @impl REPEAT_COLLABORATION.notifications
  def mentions_link(path, count)
    label = "Mentions (#{count})"
    link_to path, class: "icon-button notifications-link mentions-link", title: label, aria: { label: label } do
      safe_join([ tag.span("@", class: "mention-icon", "aria-hidden": true), (tag.span(count, class: "notification-badge", "aria-hidden": true) if count.positive?) ].compact)
    end
  end

  def notifications_link(path, count)
    label = "Notifications (#{count})"
    link_to path, class: "icon-button notifications-link", title: label, aria: { label: label } do
      safe_join([ icon("bell"), (tag.span(count, class: "notification-badge", "aria-hidden": true) if count.positive?) ].compact)
    end
  end

  def short_time_ago(time)
    seconds = [ (Time.current - time).to_i, 0 ].max
    return "now" if seconds < 45
    return "#{seconds / 60}m" if seconds < 3600
    return "#{seconds / 3600}h" if seconds < 86_400
    return "#{seconds / 86_400}d" if seconds < 604_800

    time.year == Time.current.year ? time.strftime("%-d %b") : time.strftime("%-d %b %Y")
  end
end
