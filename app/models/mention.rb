# @impl COLLABORATIVE_MENTIONS.identity
class Mention < ApplicationRecord
  belongs_to :source, polymorphic: true
  belongs_to :person

  def self.lines(record, raw, references)
    record.title = raw
    record.mention_references = references || "[]"
    record.send(:validate_mention_references)
    raise ActiveRecord::RecordInvalid, record if record.errors.any?
    offset = 0
    lines = raw.to_s.lines.filter_map do |line|
      length = line.encode("UTF-16LE").bytesize / 2
      trim = line[/\A\s*/].encode("UTF-16LE").bytesize / 2
      refs = record.mention_references.select { |ref| ref["start"] >= offset && ref["end"] <= offset + length }.map do |ref|
        ref.merge("start" => ref["start"] - offset - trim, "end" => ref["end"] - offset - trim)
      end
      offset += length
      [ line.strip, refs ] if line.strip.present?
    end
    if lines.sum { |_, refs| refs.size } != record.mention_references.size
      record.errors.add(:base, "MENTION_INVALID: Mention must belong to one surviving line")
      raise ActiveRecord::RecordInvalid, record
    end
    lines
  end

  def reference
    { "field" => field, "start" => start, "end" => finish, "text" => text, "person_id" => person_id }
  end

  # Browser selection offsets count UTF-16 code units, rather than Ruby characters.
  def self.slice(text, start, finish)
    text.encode("UTF-16LE").b.byteslice(start * 2, (finish - start) * 2)&.force_encoding("UTF-16LE")&.encode("UTF-8")
  rescue EncodingError
    nil
  end
end
