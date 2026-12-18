# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.conversations
module ConversationsHelper
  def formatted_chat_body(message)
    return formatted_mention_body(message) if message.mention_occurrences.exists?
    names = message.mentions.map { |mention| "@#{mention.fetch("name")}" }.sort_by { |name| -name.length }
    names.concat(message.body.to_s.scan(/(?<![[:alnum:]_@])@all(?![[:alnum:]_-])/i)) if message.mentions_all?
    return simple_format(message.body) if names.empty?
    pattern = Regexp.union(names)
    pieces = message.body.to_s.split(/(#{pattern})/).map do |part|
      names.include?(part) ? content_tag(:mark, part, class: "chat-mention") : ERB::Util.html_escape(part)
    end
    simple_format(safe_join(pieces), {}, sanitize: false)
  end
end
