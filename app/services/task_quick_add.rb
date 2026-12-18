# @impl PROJECT_WORK.structure
class TaskQuickAdd
  WEEKDAYS = %w[sun mon tue wed thu fri sat].freeze

  def self.date(text, today:)
    token = text.downcase.strip
    return today if token == "today"
    return today + 1 if %w[tomorrow tmrw].include?(token)
    return today + (8 - today.cwday) if token == "next week"
    day = WEEKDAYS.index(token.delete_prefix("next ")[0, 3]) if token.match?(/\A(?:next )?(?:mon|tue|wed|thu|fri|sat|sun)(?:day)?\z/)
    return today + ((day - today.wday) % 7).then { |offset| offset.zero? || token.start_with?("next ") ? offset + 7 : offset } if day
    return Date.iso8601(token) if token.match?(/\A\d{4}-\d{2}-\d{2}\z/)
    if token.match?(/\A(?:\d{1,2} [a-z]{3,9}|[a-z]{3,9} \d{1,2})\z/)
      parsed = Date.parse("#{token} #{today.year}")
      return parsed < today ? parsed.next_year : parsed
    end
    nil
  rescue Date::Error
    nil
  end

  def self.parse(attributes, projects:, today:, project_id: nil)
    attrs = attributes.to_h.symbolize_keys
    title = attrs[:title].to_s
    references = attrs[:mention_references].is_a?(String) ? JSON.parse(attrs[:mention_references]) : (attrs[:mention_references] || [])
    return [ attrs, project_id ] unless references.is_a?(Array) && references.all? { |ref| ref.is_a?(Hash) && ref["start"].is_a?(Integer) && ref["end"].is_a?(Integer) }
    cuts = []
    if project_id.blank?
      projects.sort_by { |project| -project.title.length }.each do |project|
        match = /(?:\A|\s)(\##{Regexp.escape(project.title)})(?=\s|\z)/i.match(title)
        next unless match
        project_id = project.to_param
        cuts << [ match.begin(1), match.end(1) ]
        break
      end
    end
    title.to_enum(:scan, /(?:\A|\s)(!([^!@#\n]+))/).each do
      match = Regexp.last_match
      words = match[2].split
      [ 3, 2, 1 ].each do |count|
        next if words.size < count
        token = words.first(count).join(" ")
        date = self.date(token, today: today)
        next unless date
        attrs[:target_on] = date if attrs[:target_on].blank?
        cuts << [ match.begin(1), match.begin(1) + token.length + 1 ]
        break
      end
    end
    cuts.sort.reverse_each do |first, last|
      start16 = title[0...first].encode("UTF-16LE").bytesize / 2
      end16 = title[0...last].encode("UTF-16LE").bytesize / 2
      references = references.filter_map do |ref|
        next ref unless ref["field"] == "title"
        next if ref["start"] < end16 && ref["end"] > start16
        ref["start"] >= end16 ? ref.merge("start" => ref["start"] - end16 + start16, "end" => ref["end"] - end16 + start16) : ref
      end
      title[first...last] = ""
    end
    [ attrs.merge(title: title, mention_references: references), project_id ]
  rescue JSON::ParserError
    [ attrs, project_id ]
  end
end
