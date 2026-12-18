# @impl PROJECT_WORK.structure
class TaskRead < ApplicationRecord
  belongs_to :user
  belongs_to :task
  validates :last_read_at, presence: true

  def self.mark_read!(user:, task:, time: Time.current)
    transaction do
      upsert({ user_id: user.id, task_id: task.id, last_read_at: time },
        unique_by: [ :user_id, :task_id ],
        on_duplicate: Arel.sql("last_read_at = GREATEST(task_reads.last_read_at, excluded.last_read_at)"))
      Notification.unread.where(user: user, source_type: "Comment", source_id: task.comments.select(:id)).update_all(read_at: time)
    end
  end
end
