# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
module MentionsHelper
  def mention_input(record, field, name:, label:, control: :text_area, references: nil, **options)
    scope = name.include?("[") ? name.sub(/\[[^\[]*\]$/, "") : ""
    field_id = options.fetch(:id) { name.gsub(/[\[\]]+/, "_").chomp("_") }
    builder = ActionView::Helpers::FormBuilder.new(scope, record, self, {})
    render "shared/mention_field", form: builder, record: record, field: field, scope: scope,
      label: label, label_class: nil, control: control,
      references_name: references || (scope.present? ? "#{scope}[mention_references]" : "mention_references"),
      options: options.merge(name: name, id: field_id)
  end

  def formatted_criterion(project, item)
    offset = 0
    project.done_when.each do |criterion|
      break if criterion["id"] == item["id"]
      offset += criterion["text"].encode("UTF-16LE").bytesize / 2 + 1
    end
    formatted_mention_body(project, "done_when_text", paragraph: false, start: offset, finish: offset + item["text"].encode("UTF-16LE").bytesize / 2)
  end

  def formatted_mention_body(record, field = "body", paragraph: true, start: 0, finish: nil)
    text = record.mention_text(field.to_s)
    cursor = start
    finish ||= text.encode("UTF-16LE").bytesize / 2
    pieces = []
    record.mention_occurrences.where(field: field.to_s).where("start >= ? AND finish <= ?", start, finish).order(:start).each do |mention|
      pieces << ERB::Util.html_escape(Mention.slice(text, cursor, mention.start))
      pieces << content_tag(:mark, mention.text, class: "chat-mention", data: { person_id: mention.person_id })
      cursor = mention.finish
    end
    pieces << ERB::Util.html_escape(Mention.slice(text, cursor, finish))
    paragraph ? simple_format(safe_join(pieces), {}, sanitize: false) : safe_join(pieces)
  end
end
