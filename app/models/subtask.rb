# @impl PROJECT_WORK.structure
class Subtask < ApplicationRecord
  belongs_to :task
  validates :title, presence: true, length: { maximum: 140 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :done, inclusion: { in: [ true, false ] }

  def move!(direction:)
    unless %w[up down].include?(direction)
      errors.add(:base, "Choose up or down")
      raise ActiveRecord::RecordInvalid, self
    end

    task.project.with_lock do
      items = task.subtasks.reload.to_a
      index = items.index(self) || raise(ActiveRecord::RecordNotFound)
      destination = index + (direction == "up" ? -1 : 1)
      if destination.between?(0, items.size - 1)
        items.insert(destination, items.delete_at(index))
        items.each_with_index { |item, position| item.update!(position: position) if item.position != position }
      end
    end
  end
end
