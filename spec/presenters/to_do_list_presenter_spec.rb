# frozen_string_literal: true

#
# Copyright (C) 2018 - present Instructure, Inc.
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

describe "ToDoListPresenter" do
  include Rails.application.routes.url_helpers

  context "grading assignments" do
    let(:course1) { Course.create! }
    let(:course2) { Course.create! }
    let(:student) { user_with_multiple_enrollments("StudentEnrollment") }
    let(:grader) { user_with_multiple_enrollments("TeacherEnrollment") }

    def user_with_multiple_enrollments(enrollment_type)
      result = course_with_user(enrollment_type, course: course1, active_all: true).user
      course_with_user(enrollment_type, user: result, course: course2, active_all: true).user
    end

    before do
      Assignment.create!(
        context: course1,
        title: "assignment1",
        submission_types: "online_text_entry",
      ).submit_homework(student, body: "biscuits!!! and potatoes")
      Assignment.create!(
        context: course2,
        title: "assignment2",
        submission_types: "online_text_entry",
      ).submit_homework(student, body: "i really like potatoes")
    end

    it "returns for assignments that need grading for a teacher that is a grader" do
      presenter = ToDoListPresenter.new(nil, grader, nil)
      expect(presenter.needs_grading.map(&:title)).to contain_exactly("assignment1", "assignment2")
    end

    it "does not explode if the teacher is also a cross-shard site admin" do
      expect_any_instantiation_of(grader).to receive(:roles).and_return(["consortium_admin"])
      presenter = ToDoListPresenter.new(nil, grader, nil)
      expect(presenter.needs_grading.map(&:title)).to contain_exactly("assignment1", "assignment2")
    end

    it "doesnt returns for assignments that need grading for a teacher that isnt a grader" do
      RoleOverride.create!(context: course1.account,
                           permission: "manage_grades",
                           role: teacher_role,
                           enabled: false)

      presenter = ToDoListPresenter.new(nil, grader, nil)
      expect(presenter.needs_grading.size).to eq(0)
    end
  end
end
