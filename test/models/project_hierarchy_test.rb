require "test_helper"

# @covers PROJECT_WORK.hierarchy
class ProjectHierarchyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "simultaneous opposite parent changes cannot create a cycle" do
    studio = Studio.create!(name: "Hierarchy concurrency")
    first = studio.projects.create!(title: "First")
    second = studio.projects.create!(title: "Second")
    ready, start = Queue.new, Queue.new
    workers = [ [ first.id, second.id ], [ second.id, first.id ] ].map do |id, parent_id|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          project = Project.find(id)
          ready << true
          start.pop
          project.update(parent_id: parent_id)
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    assert_equal [ false, true ], workers.map(&:value).sort_by(&:to_s)
    assert_equal 1, studio.projects.where.not(parent_id: nil).count
  ensure
    studio&.projects&.update_all(parent_id: nil)
    studio&.projects&.destroy_all
    studio&.destroy!
  end
end
