# frozen_string_literal: true

# Explicit release check, not auto-discovered: private archives never enter CI.
# SPEC_TIME_LIMIT_ABSOLUTE=600 CONTEST_ARCHIVES=/private bundle exec rspec spec/models/content_migration/contest_archives.rb
require_relative "course_copy_helper"
require "webmock/rspec"

RSpec.describe ContentMigration, "legacy contest archives" do
  def archive_checksums(path)
    Zip::File.open(path) do |zip|
      zip.select { |entry| entry.file? && entry.name.start_with?("web_resources/") }.map do |entry|
        digest = Digest::SHA256.new
        entry.get_input_stream do |stream|
          while (chunk = stream.read(65_536))
            digest.update(chunk)
          end
        end
        digest.hexdigest
      end
    end
  end

  def course_checksums(course)
    course.attachments.map do |file|
      digest = Digest::SHA256.new
      file.open { |chunk| digest.update(chunk) }
      digest.hexdigest
    end
  end

  def import_archive(path, account)
    course_with_teacher(account:, active_all: true)
    migration = @course.content_migrations.create!(user: @teacher, migration_type: "canvas_cartridge_importer")
    migration.migration_settings["import_immediately"] = true
    File.open(path, "rb") do |archive|
      migration.attachment = Attachment.create!(context: migration, uploaded_data: archive, filename: "contest.zip")
    end
    migration.save!
    migration.queue_migration
    run_jobs
    expect(migration.reload.workflow_state).to eq "imported"
    @course
  end

  # Separate runs can share only the cartridge and a comparison digest.
  # Do not write a serialized course snapshot, file list or rubric text.
  def fingerprint(snapshot, checksums)
    canonical = snapshot.transform_values do |value|
      value.is_a?(Hash) ? value.map { |record, count| [JSON.generate(record), count] }.sort : value
    end
    Digest::SHA256.hexdigest(JSON.generate([canonical, checksums.sort]))
  end

  def exercise_submission(course, judge)
    assignment = course.assignments.active.detect do |item|
      item.submission_types_array.include?("online_upload") && item.allowed_extensions.blank? && !item.group_category_id
    end
    expect(assignment).to be_present
    participant = User.create!(name: "Acceptance participant")
    course.enroll_student(participant, enrollment_state: "active")
    file = participant.attachments.create!(context: participant, filename: "solution.txt", uploaded_data: StringIO.new("Contest solution"))
    submission = assignment.submit_homework(participant, submission_type: "online_upload", attachments: [file])
    assignment.grade_student(participant, score: 1, grader: judge)
    expect(submission.reload.score).to eq 1
    expect(submission.attachments.map(&:id)).to eq [file.id]
  end

  def course_snapshot(course)
    {
      modules: course.context_modules.order(:position).map do |mod|
        [mod.name, mod.content_tags.active.order(:position).pluck(:content_type, :title, :indent)]
      end,
      pages: course.wiki_pages.pluck(:title).sort,
      groups: course.assignment_groups.order(:position).pluck(:name, :group_weight),
      assignments: course.assignments.map do |assignment|
        [assignment.title, assignment.submission_types, assignment.points_possible,
         assignment.due_at, assignment.unlock_at, assignment.lock_at, assignment.assignment_group.name,
         assignment.rubric&.title, assignment.rubric_association&.use_for_grading]
      end.tally,
      rubrics: course.rubrics.map do |rubric|
        criteria = rubric.data.map do |criterion|
          ratings = criterion[:ratings].map { |rating| rating.values_at(:description, :long_description, :points) }
          [criterion[:description], criterion[:long_description], criterion[:points], !!criterion[:ignore_for_scoring], ratings]
        end
        [rubric.title, rubric.points_possible, criteria]
      end.tally
    }
  end

  {
    2023 => [52, 74, 77, 4, 15, 15, 0],
    2024 => [12, 22, 21, 1, 5, 5, 0],
    2025 => [12, 23, 21, 1, 7, 5, 14],
    2026 => [12, 23, 23, 1, 7, 5, 14],
    2027 => [12, 23, 23, 1, 7, 5, 14],
    "state-template" => [5, 7, 4, 1, 0, 0, 0]
  }.each do |year, expected|
    it "round trips the #{year} contest across root accounts with standalone rubrics and intact files" do
      if ENV.key?("CONTEST_RECEIVE")
        base = File.join(ENV.fetch("CONTEST_RECEIVE"), year.to_s)
        restored = import_archive("#{base}.imscc", Account.default)
        expect(fingerprint(course_snapshot(restored), course_checksums(restored))).to eq File.read("#{base}.sha256").strip
        exercise_submission(restored, @teacher)
        next
      end

      path = File.join(ENV.fetch("CONTEST_ARCHIVES"), "tca-#{year}-export.imscc")
      source = import_archive(path, Account.default)
      criteria = source.rubrics.flat_map(&:data)
      expect(criteria.filter_map { |criterion| criterion[:learning_outcome_id] }).to be_empty
      references, scored = criteria.partition { |criterion| criterion[:ignore_for_scoring] }
      expect([source.context_modules.count, source.wiki_pages.count, source.assignments.count,
              source.assignment_groups.count, source.rubrics.count, references.size, scored.size]).to eq expected
      checksums = archive_checksums(path)
      expect(course_checksums(source)).to match_array(checksums)
      snapshot = course_snapshot(source)

      owner = @teacher
      course_with_teacher(user: owner, account: source.account, active_all: true)
      copy = @course.content_migrations.create!(
        user: owner, source_course: source, migration_type: "course_copy_importer",
        copy_options: { everything: "1" }
      )
      copy.migration_settings[:import_immediately] = true
      copy.set_default_settings
      copy.save!
      Canvas::Migration::Worker::CourseCopyWorker.new.perform(copy)
      expect(copy.reload.workflow_state).to eq "imported"
      expect(course_checksums(@course.reload)).to match_array(checksums)
      copied = course_snapshot(@course)
      snapshot.each do |field, value|
        expect(copied.fetch(field)).to eq(value), "Changed #{field} during #{year} course copy"
      end

      exercise_submission(@course, owner)
      exercise_submission(source, owner)

      export = source.content_exports.create!(user: owner, export_type: ContentExport::COMMON_CARTRIDGE)
      export.export(synchronous: true)
      expect(export.error_messages).to be_empty
      expect(export.reload.workflow_state).to eq "exported"
      file = export.attachment.open
      begin
        expect(archive_checksums(file.path)).to match_array(checksums)
        if ENV.key?("CONTEST_HANDOFF")
          base = File.join(ENV.fetch("CONTEST_HANDOFF"), year.to_s)
          File.open("#{base}.imscc", "wbx", 0o600) { |output| IO.copy_stream(file.path, output) }
          File.open("#{base}.sha256", "wx", 0o600) { |output| output.puts fingerprint(snapshot, checksums) }
          next
        end

        destination = import_archive(file.path, Account.create!(name: "Independent contest"))
        expect(destination.root_account_id).not_to eq source.root_account_id
        expect(course_checksums(destination)).to match_array(checksums)
        exercise_submission(destination, @teacher)
        restored = course_snapshot(destination)
        snapshot.each do |field, value|
          expect(restored.fetch(field)).to eq(value), "Changed #{field} during #{year} round trip"
        end
      ensure
        file.close
      end
    end
  end
end
