# frozen_string_literal: true

#
# Copyright (C) 2017 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under
# the terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License along
# with this program. If not, see <http://www.gnu.org/licenses/>.

describe AssignmentUtil do
  before :once do
    course_with_teacher(active_all: true)
    student_in_course(active_all: true, user_name: "a student")
  end

  let(:assignment) do
    @course.assignments.create!(assignment_valid_attributes)
  end

  describe "process_due_date_reminder" do
    let(:submission_for) do
      lambda do |user|
        Submission.find_by(assignment_id: assignment.id, user_id: user.id)
      end
    end

    it "alerts students who have not submitted" do
      expect(described_class).to receive(:alert_unaware_student).with(anything, assignment:, submission: submission_for[@student])

      described_class.process_due_date_reminder("Assignment", assignment.id)
    end

    it "does not alert students who have seen the assignment within the last 3 days" do
      expect(described_class).not_to receive(:alert_unaware_student)

      AssetUserAccess.create!({
                                asset_category: "assignments",
                                asset_code: assignment.asset_string,
                                context: @course,
                                last_access: 1.day.ago,
                                user_id: @student,
                              })

      described_class.process_due_date_reminder("Assignment", assignment.id)
    end

    it "alerts students who have not submitted, even if they have seen the assignment sometime in the past" do
      expect(described_class).to receive(:alert_unaware_student)

      AssetUserAccess.create!({
                                asset_category: "assignments",
                                asset_code: assignment.asset_string,
                                context: @course,
                                last_access: 4.days.ago,
                                user_id: @student,
                              })

      described_class.process_due_date_reminder("Assignment", assignment.id)
    end

    it "does not notify students in other sections" do
      section_a = @course.course_sections.create!
      section_a_user_1 = student_in_course(active_all: true, section: section_a).student
      section_a_user_2 = student_in_course(active_all: true, section: section_a).student
      section_a_ao = create_section_override_for_assignment(assignment, course_section: section_a)

      section_b = @course.course_sections.create!
      student_in_course(active_all: true, section: section_b).student
      create_section_override_for_assignment(assignment, course_section: section_b)

      expect(described_class).to receive(:alert_unaware_student).with(anything, assignment:, submission: submission_for[section_a_user_1])

      expect(described_class).to receive(:alert_unaware_student).with(anything, assignment:, submission: submission_for[section_a_user_2])

      described_class.process_due_date_reminder(section_a_ao.class.name, section_a_ao.id)
    end

    it "does nothing if assignment could not be found" do
      expect(described_class).not_to receive(:alert_unaware_student)
      described_class.process_due_date_reminder("Assignment", "asdfasdf")
    end

    it "does nothing if assignment override could not be found" do
      expect(described_class).not_to receive(:alert_unaware_student)
      described_class.process_due_date_reminder("AssignmentOverride", "asdfasdf")
    end

    it "does nothing if assignment has no due date" do
      expect(described_class).not_to receive(:alert_unaware_student)
      assignment.update_attribute(:due_at, nil)
      described_class.process_due_date_reminder("Assignment", assignment.id)
    end

    it "actually alerts the student" do
      notification = Notification.create!(name: "Upcoming Assignment Alert", category: "TestImmediately")

      expect(BroadcastPolicy.notifier).to receive(:send_notification).with(
        assignment,
        notification.name,
        notification,
        [@student],
        hash_including(
          assignment_due_date: Submission.find_by(
            assignment_id: assignment.id,
            user_id: @student.id
          ).cached_due_date
        )
      )

      described_class.process_due_date_reminder("Assignment", assignment.id)
    end
  end
end
