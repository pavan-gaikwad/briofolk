# @impl PUBLIC_IDS.resolve
module PublicId
  extend ActiveSupport::Concern

  PATTERN = /\A[a-z][a-z0-9]{7}\z/
  TOKEN = /\A[a-zA-Z][a-zA-Z0-9]{7}\z/
  class Exhausted < StandardError; end

  included do
    before_validation :assign_public_id, if: -> { new_record? && public_id.blank? }
    validates :public_id, presence: true, format: { with: PATTERN }
  end

  class_methods do
    def generate_public_id
      alphabet = [ *"a".."z", *"0".."9" ]
      ("a".."z").to_a.sample + Array.new(7) { alphabet.sample }.join
    end

    def slug_for(label)
      text = label.to_s.unicode_normalize(:nfc).downcase
      text = text.gsub(/[^\p{Alnum}]+/, "-")
      text[0, 48].to_s.sub(/-+\z/, "")
    end

    def locate_public(relation, segment)
      segment = segment.to_s
      if segment.match?(/\A\d+\z/)
        relation.find_by(id: segment)
      else
        token = segment.split("-").last.to_s
        return unless token.match?(TOKEN)
        relation.find_by(public_id: token.downcase)
      end
    end
  end

  def public_label
    ""
  end

  def initialize_dup(other)
    super
    self.public_id = nil
  end

  def to_param
    slug = self.class.slug_for(public_label)
    slug.present? ? "#{slug}-#{public_id}" : public_id
  end

  private
    def assign_public_id
      return if public_id.present?
      8.times do
        candidate = self.class.generate_public_id
        next if self.class.where(public_id: candidate).exists?
        self.public_id = candidate
        return
      end
      raise Exhausted
    end
end
