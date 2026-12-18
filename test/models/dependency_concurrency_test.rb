require "test_helper"

# @covers STUDIO_NOW.dependencies
class DependencyConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "opposite concurrent dependencies cannot create a cycle" do
    studio = Studio.create!(name: "Dependency concurrency")
    project = studio.projects.create!(title: "Work")
    first = project.phases.create!(title: "First")
    second = project.phases.create!(title: "Second")
    actor = users(:one)
    ready, start = Queue.new, Queue.new
    threads = [ [ first.id, second.id ], [ second.id, first.id ] ].map do |source, target|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          edge = WorkDependency.new(studio: Studio.find(studio.id), prerequisite: Phase.find(source), dependent: Phase.find(target), user: actor)
          ready << true
          start.pop
          edge.save
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    assert_equal [ false, true ], threads.map(&:value).sort_by(&:to_s)
    assert_equal 1, WorkDependency.where(studio: studio).active.count
  ensure
    WorkDependency.where(studio: studio).delete_all
    project&.phases&.destroy_all
    project&.reload&.destroy!
    studio&.reload&.destroy!
  end
end
