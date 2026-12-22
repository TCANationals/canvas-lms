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
#

describe PlannerController do
  before :once do
    Account.find_or_create_by!(id: 0).update(name: "Dummy Root Account", workflow_state: "deleted", root_account_id: nil)
    course_with_teacher(active_all: true)
    student_in_course(active_all: true)
    @group = @course.assignment_groups.create(name: "some group")
    @assignment = course_assignment
    @assignment2 = course_assignment
    @assignment.unmute!
    @assignment2.unmute!
  end

  def course_assignment
    @course.assignments.create(
      title: "some assignment #{@course.assignments.count}",
      assignment_group: @group,
      due_at: 1.week.from_now
    )
  end

  context "unauthenticated" do
    it "returns unauthorized" do
      get :index
      assert_unauthorized
    end
  end

  context "as student" do
    before do
      user_session(@student)
    end

    describe "GET #index" do
      it "returns http success" do
        get :index
        expect(response).to be_successful
      end

      it "includes items from all enrolled courses regardless of favorites when using include all_courses" do
        favorited_course = @course
        course_with_student(user: @student, active_all: true)
        unfavorited_course = @course
        unfavorited_assignment = unfavorited_course.assignments.create!(
          title: "unfavorited assignment",
          due_at: 1.week.from_now
        )

        @student.favorites.create!(context: favorited_course)

        get :index, params: { include: ["all_courses"] }
        response_json = json_parse(response.body)
        assignment_ids = response_json.select { |i| i["plannable_type"] == "assignment" }.pluck("plannable_id")

        expect(assignment_ids).to include(@assignment.id)
        expect(assignment_ids).to include(@assignment2.id)
        expect(assignment_ids).to include(unfavorited_assignment.id)
      end

      it "renders unauthorized if student in limited access account" do
        @course.root_account.enable_feature!(:allow_limited_access_for_students)
        @course.account.settings[:enable_limited_access_for_students] = true
        @course.account.save!
        get :index
        expect(response.code.to_i).to be 401
      end

      it "checks the planner cache" do
        found_planner_meta_request = false
        found_planner_items_request = false
        allow(Rails.cache).to receive(:fetch) do |cache_key, &block|
          if cache_key.include?("planner_items_meta")
            found_planner_meta_request = true
            "meta-cache-key"
          elsif cache_key.include?("meta-cache-key")
            found_planner_items_request = true
            block.call
          else
            block.call
          end
        end
        get :index
        expect(found_planner_meta_request).to be true
        expect(found_planner_items_request).to be true
      end

      it "shows wiki pages with todo dates" do
        wiki_page_model(course: @course)
        @page.todo_date = 1.day.from_now
        @page.save!
        get :index
        response_json = json_parse(response.body)
        expect(response_json.length).to eq 3
        page = response_json.detect { |i| i["plannable_id"] == @page.id }
        expect(page["plannable_type"]).to eq "wiki_page"
      end

      it "shows planner notes for the user" do
        planner_note_model(course: @course)
        get :index
        response_json = json_parse(response.body)
        note = response_json.detect { |i| i["plannable_type"] == "planner_note" }
        expect(response_json.length).to eq 3
        expect(note["plannable"]["title"]).to eq @planner_note.title
      end

      it "shows planner overrides created on quizzes" do
        quiz = quiz_model(course: @course, due_at: 1.day.from_now)
        PlannerOverride.create!(plannable_id: quiz.id, plannable_type: Quizzes::Quiz, user_id: @student.id)
        get :index
        response_json = json_parse(response.body)
        quiz_json = response_json.find { |rj| rj["plannable_id"] == quiz.id }
        expect(quiz_json["planner_override"]["plannable_id"]).to eq quiz.id
        expect(quiz_json["planner_override"]["plannable_type"]).to eq "quiz"
      end

      it "shows planner overrides created on wiki pages" do
        page = wiki_page_model(course: @course, todo_date: 1.day.from_now)
        PlannerOverride.create!(plannable_id: page.id, plannable_type: WikiPage, user_id: @student.id)
        get :index
        response_json = json_parse(response.body)
        page_json = response_json.find { |rj| rj["plannable_id"] == page.id }
        expect(page_json["planner_override"]["plannable_id"]).to eq page.id
        expect(page_json["planner_override"]["plannable_type"]).to eq "wiki_page"
      end

      it "shows peer review tasks for the user" do
        @current_user = @student
        reviewee = course_with_student(course: @course, active_all: true).user
        assignment_model(course: @course, peer_reviews: true)
        submission = submission_model(assignment: @assignment, user: reviewee)
        assessor_submission = @assignment.submit_homework(@current_user, submission_type: "online_text_entry", body: "text")
        assessment_request = AssessmentRequest.create!(
          assessor: @current_user,
          assessor_asset: assessor_submission,
          asset: submission,
          user: reviewee
        )
        get :index
        response_json = json_parse(response.body)
        peer_review = response_json.detect { |i| i["plannable_type"] == "assessment_request" }
        expect(peer_review["plannable"]["id"]).to eq assessment_request.id
        expect(peer_review["plannable"]["title"]).to eq @assignment.title
        expect(peer_review["html_url"]).to match "/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{reviewee.id}"
      end

      it "shows peer reviews for assignments with no 'everyone' date and no peer review date" do
        @current_user = @student
        reviewee = user_model
        differentiated_assignment(course: @course, peer_reviews: true, due_at: nil)
        @override.update(due_at: Time.zone.now, due_at_overridden: true)
        add_section("section 2").enroll_user(reviewee, "StudentEnrollment", "active")
        create_section_override_for_assignment(@assignment, due_at: nil, course_section: @course_section)
        submission_model(assignment: @assignment, user: reviewee)
        assessment_request = @assignment.assign_peer_review(@current_user, reviewee)
        get :index
        response_json = json_parse(response.body)
        peer_review = response_json.detect { |i| i["plannable_type"] == "assessment_request" }
        expect(peer_review["plannable"]["id"]).to eq assessment_request.id
        expect(peer_review["plannable_date"]).to eq @assignment.submissions.find_by(user: @current_user).cached_due_date.iso8601
      end

      it "marks peer reviews as done when they are completed, if they have been marked as incomplete by an override" do
        @current_user = @student
        reviewee = course_with_student(course: @course, active_all: true).user
        assignment_model(course: @course, peer_reviews: true, due_at: 1.day.ago, peer_reviews_due_at: 1.day.from_now)
        submission_model(assignment: @assignment, user: reviewee)
        assessment_request = @assignment.assign_peer_review(@current_user, reviewee)
        PlannerOverride.create!(user: @current_user, plannable_id: assessment_request.id, plannable_type: "AssessmentRequest", marked_complete: false)
        @submission.add_comment(comment: "comment", author: @current_user, assessment_request:)
        assessment_request.save!
        get :index, params: { start_date: @start_date, end_date: @end_date }
        response_json = json_parse(response.body)
        peer_review = response_json.detect { |i| i["plannable_type"] == "assessment_request" }
        expect(peer_review["planner_override"]["plannable_id"]).to eq assessment_request.id
        expect(peer_review["planner_override"]["marked_complete"]).to be true
      end

      context "include_concluded" do
        before :once do
          @u = User.create!

          # No conclusions
          @c1 = course_with_student(active_all: true, user: @u).course
          @a1 = course_assignment
          @pn1 = planner_note_model(todo_date: 1.day.from_now, course: @c1)

          # Concluded enrollment
          @e2 = course_with_student(active_all: true, user: @u)
          @c2 = @e2.course
          @a2 = course_assignment
          @e2.conclude

          # Soft-concluded course
          @c3 = course_with_student(active_all: true, user: @u).course
          @a3 = course_assignment
          @pn3 = planner_note_model(todo_date: 1.day.from_now, course: @c3)
          @c3.conclude_at = 2.days.ago
          @c3.restrict_enrollments_to_course_dates = true
          @c3.save!
        end

        before do
          user_session(@u)
        end

        it "does not include objects from concluded courses by default" do
          get :index
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).to include ["assignment", @a1.id]
          expect(items).to include ["planner_note", @pn1.id]
          expect(items).not_to include ["assignment", @a2.id]
          expect(items).not_to include ["assignment", @a3.id]
          expect(items).not_to include ["planner_note", @pn3.id]
        end

        it "includes objects from concluded courses if specified, but never from concluded enrollments" do
          get :index, params: { include: %w[concluded] }
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).to include ["assignment", @a1.id]
          expect(items).to include ["planner_note", @pn1.id]
          expect(items).not_to include ["assignment", @a2.id]
          expect(items).to include ["assignment", @a3.id]
          expect(items).to include ["planner_note", @pn3.id]
        end
      end

      context "with context codes" do
        before :once do
          @course1 = course_with_student(active_all: true).course
          @course2 = course_with_student(active_all: true, user: @student).course
          group_category(context: @course1)
          @group = @group_category.groups.create!(context: @course1)
          @group.add_user(@student, "accepted")
          @assignment1 = assignment_model(course: @course1, due_at: 1.day.from_now)
          @assignment2 = assignment_model(course: @course2, due_at: 1.day.from_now)
          @group_assignment = @course1.assignments.create!(group_category: @group_category, due_at: 1.day.from_now)
          @course_page = wiki_page_model(course: @course1, todo_date: 1.day.from_now)
          @group_page = wiki_page_model(todo_date: 1.day.from_now, course: @group)
          @assignment3 = assignment_model(course: @course1, due_at: Time.zone.now, only_visible_to_overrides: true)
          create_adhoc_override_for_assignment(@assignment3, @student, { due_at: 2.days.ago })
          @quiz = @course1.quizzes.create!(quiz_type: "practice_quiz", due_at: 1.day.from_now).publish!
          create_adhoc_override_for_assignment(@quiz, @student, { due_at: 2.days.ago })
          @user_note = planner_note_model(user: @student, todo_date: 1.day.ago)
          @course1_note = planner_note_model(user: @student, todo_date: 1.day.from_now, course: @course1)
          @course2_note = planner_note_model(user: @student, todo_date: 1.day.from_now, course: @course2)
          @deleted_page = wiki_page_model(course: @course1, todo_date: 1.day.from_now)
          @deleted_page.destroy
        end

        before do
          user_session(@student)
        end

        it "includes all data by default" do
          get :index, params: { per_page: 50 }
          response_json = json_parse(response.body)
          expect(response_json.length).to be 10
        end


        it "does not restrict user if session has appropriate permissions for public_to_auth course" do
          @course.update_attribute(:is_public_to_auth_users, true)
          user_factory(active_all: true)
          user_session(@user)
          get :index, params: { context_codes: [@course.asset_string] }
          assert_status(200)
        end

        it "only returns data from contexted courses if specified" do
          get :index, params: { context_codes: [@course1.asset_string] }
          response_json = json_parse(response.body)
          response_hash = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(response_hash).to include(["assignment", @assignment1.id])
          expect(response_hash).to include(["assignment", @group_assignment.id])
          expect(response_hash).to include(["wiki_page", @course_page.id])
          expect(response_hash).to include(["assignment", @assignment3.id])
          expect(response_hash).to include(["quiz", @quiz.id])
          expect(response_hash).to include(["planner_note", @course1_note.id])
          expect(response_hash.length).to be 6
        end

        it "only returns data from contexted users if specified" do
          get :index, params: { context_codes: [@user.asset_string] }
          response_json = json_parse(response.body)
          response_hash = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(response_hash).to include(["planner_note", @user_note.id])
          expect(response_hash.length).to be 1
        end

        it "returns items from all context_codes specified" do
          get :index, params: { context_codes: [@user.asset_string, @group.asset_string] }
          response_json = json_parse(response.body)
          response_hash = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(response_hash).to include(["planner_note", @user_note.id])
          expect(response_hash).to include(["wiki_page", @group_page.id])
          expect(response_hash.length).to be 2
        end

        it "returns items from all context_codes specified for group and a different course" do
          get :index, params: { context_codes: [@group.asset_string, @course2.asset_string] }
          response_json = json_parse(response.body)
          response_hash = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          # stuff from course
          expect(response_hash).to include(["assignment", @assignment2.id])
          expect(response_hash).to include(["planner_note", @course2_note.id])
          # stuff from group of other course
          expect(response_hash).to include(["wiki_page", @group_page.id])
          expect(response_hash.length).to be 3
        end

        it "returns forbidden if the user doesn't have read permission on a context_code" do
          course_with_teacher(active_all: true)
          assignment_model(course: @course, due_at: 1.day.from_now)

          get :index, params: { context_codes: [@course.asset_string] }
          assert_forbidden
        end

        it "filters ungraded_todo_items" do
          get :index, params: { filter: "ungraded_todo_items" }
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(items).to match_array(
            [["wiki_page", @course_page.id],
             ["wiki_page", @group_page.id]]
          )
        end

        context "incomplete_items filter" do
          it "filters incomplete_items excluding completed assignments and overridden items" do
            submitted_assignment = assignment_model(course: @course1, title: "submitted assignment", due_at: 1.week.from_now)
            submitted_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "some text")
            incomplete_assignment = assignment_model(course: @course1, title: "incomplete assignment", due_at: 2.weeks.from_now)

            marked_complete_quiz = quiz_model(course: @course1, title: "marked complete quiz", due_at: 3.weeks.from_now, quiz_type: "practice_quiz")
            marked_complete_quiz.publish!
            PlannerOverride.create!(plannable: marked_complete_quiz, user: @student, marked_complete: true)

            incomplete_quiz = quiz_model(course: @course1, title: "incomplete quiz", due_at: 4.weeks.from_now, quiz_type: "practice_quiz")
            incomplete_quiz.publish!

            get :index, params: {
              filter: "incomplete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 6.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            incomplete_items = response_json.pluck("plannable_type", "plannable_id")
            expect(incomplete_items).not_to include(["assignment", submitted_assignment.id], ["quiz", marked_complete_quiz.id])
            expect(incomplete_items).to include(["assignment", incomplete_assignment.id], ["quiz", incomplete_quiz.id])
          end

          it "applies incomplete filtering to all supported planner item types" do
            test_items = {
              assignment: assignment_model(course: @course1, due_at: 1.week.from_now),
              quiz: quiz_model(course: @course1, due_at: 2.weeks.from_now, quiz_type: "practice_quiz").tap(&:publish!),
              planner_note: planner_note_model(course: @course1, user: @student, todo_date: 3.weeks.from_now),
              wiki_page: wiki_page_model(course: @course1, todo_date: 6.weeks.from_now)
            }

            test_items.each_value { |item| PlannerOverride.create!(plannable: item, user: @student, marked_complete: true) }

            get :index, params: {
              filter: "incomplete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 8.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            returned_items = response_json.pluck("plannable_type", "plannable_id")
            test_items = test_items.map { |type, item| [type.to_s, item.id] }
            expect(returned_items).not_to include(*test_items)
          end

          it "respects PlannerOverride precedence over submission status for incomplete_items filter" do
            submitted_assignment = assignment_model(course: @course1, due_at: 1.week.from_now)
            submitted_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "submission")
            PlannerOverride.create!(plannable: submitted_assignment, user: @student, marked_complete: false)

            get :index, params: {
              filter: "incomplete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 4.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            expect(response_json.pluck("plannable_id")).to include(submitted_assignment.id)
          end

          it "excludes assignments with complete overrides regardless of submission status" do
            submitted_assignment = assignment_model(course: @course1, title: "submitted assignment", due_at: 1.week.from_now)
            submitted_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "submission")
            PlannerOverride.create!(plannable: submitted_assignment, user: @student, marked_complete: true)
            unsubmitted_assignment = assignment_model(course: @course1, title: "unsubmitted assignment", due_at: 2.weeks.from_now)
            PlannerOverride.create!(plannable: unsubmitted_assignment, user: @student, marked_complete: true)

            get :index, params: {
              filter: "incomplete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 4.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            assignment_ids = response_json.pluck("plannable_id")
            expect(assignment_ids).not_to include(submitted_assignment.id, unsubmitted_assignment.id)
          end

          it "excludes assignments from courses the student is not enrolled in" do
            unenrolled_course = course_factory(active_all: true)
            other_assignment = assignment_model(course: unenrolled_course, due_at: 1.week.from_now)

            get :index, params: {
              filter: "incomplete_items",
              start_date: 2.weeks.ago.iso8601,
              end_date: 4.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            expect(response_json.pluck("plannable_id")).not_to include(other_assignment.id)
          end
        end

        context "complete_items filter" do
          it "filters complete_items including completed assignments and overridden items" do
            submitted_assignment = assignment_model(course: @course1, title: "submitted assignment", due_at: 1.week.from_now)
            submitted_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "some text")
            incomplete_assignment = assignment_model(course: @course1, title: "incomplete assignment", due_at: 2.weeks.from_now)

            marked_complete_quiz = quiz_model(course: @course1, title: "marked complete quiz", due_at: 3.weeks.from_now, quiz_type: "practice_quiz")
            marked_complete_quiz.publish!
            PlannerOverride.create!(plannable: marked_complete_quiz, user: @student, marked_complete: true)

            incomplete_quiz = quiz_model(course: @course1, title: "incomplete quiz", due_at: 4.weeks.from_now, quiz_type: "practice_quiz")
            incomplete_quiz.publish!

            get :index, params: {
              filter: "complete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 6.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            complete_items = response_json.pluck("plannable_type", "plannable_id")
            expect(complete_items).to include(["assignment", submitted_assignment.id], ["quiz", marked_complete_quiz.id])
            expect(complete_items).not_to include(["assignment", incomplete_assignment.id], ["quiz", incomplete_quiz.id])
          end

          it "applies complete filtering to all supported planner item types" do
            test_items = {
              assignment: assignment_model(course: @course1, due_at: 1.week.from_now),
              quiz: quiz_model(course: @course1, due_at: 2.weeks.from_now, quiz_type: "practice_quiz").tap(&:publish!),
              planner_note: planner_note_model(course: @course1, user: @student, todo_date: 3.weeks.from_now),
              wiki_page: wiki_page_model(course: @course1, todo_date: 6.weeks.from_now)
            }

            test_items.each_value { |item| PlannerOverride.create!(plannable: item, user: @student, marked_complete: true) }

            get :index, params: {
              filter: "complete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 8.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            returned_items = response_json.pluck("plannable_type", "plannable_id")
            test_items = test_items.map { |type, item| [type.to_s, item.id] }
            expect(returned_items).to include(*test_items)
          end

          it "respects PlannerOverride precedence over submission status for complete_items filter" do
            submitted_assignment = assignment_model(course: @course1, due_at: 1.week.from_now)
            submitted_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "submission")
            PlannerOverride.create!(plannable: submitted_assignment, user: @student, marked_complete: false)

            get :index, params: {
              filter: "complete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 4.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            expect(response_json.pluck("plannable_id")).not_to include(submitted_assignment.id)
          end

          it "includes assignments with complete overrides regardless of submission status" do
            submitted_assignment = assignment_model(course: @course1, title: "submitted assignment", due_at: 1.week.from_now)
            submitted_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "submission")
            PlannerOverride.create!(plannable: submitted_assignment, user: @student, marked_complete: true)
            unsubmitted_assignment = assignment_model(course: @course1, title: "unsubmitted assignment", due_at: 2.weeks.from_now)
            PlannerOverride.create!(plannable: unsubmitted_assignment, user: @student, marked_complete: true)

            get :index, params: {
              filter: "complete_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 4.weeks.from_now.iso8601
            }

            response_json = json_parse(response.body)
            assignment_ids = response_json.pluck("plannable_id")
            expect(assignment_ids).to include(submitted_assignment.id, unsubmitted_assignment.id)
          end

        end

        it "filters all_ungraded_todo_items for teachers, including unpublished items" do
          @course_page.unpublish
          user_session @course1.teachers.first
          get :index, params: {
            filter: "all_ungraded_todo_items",
            context_codes: [@course1.asset_string, @group.asset_string],
            start_date: 2.weeks.ago.iso8601,
            end_date: 2.weeks.from_now.iso8601
          }
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(items).to match_array(
            [["wiki_page", @course_page.id],
             ["wiki_page", @group_page.id]]
          )
        end

        describe "with public syllabus courses" do
          before :once do
            @ps_page = @course2.wiki_pages.create! title: "kthxbai", todo_date: 1.day.from_now
            @course2.public_syllabus = true
            @course2.save!
          end

          it "allows unauthenticated users to view all_ungraded_todo_items" do
            remove_user_session
            get :index, params: {
              filter: "all_ungraded_todo_items",
              context_codes: [@course2.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 2.weeks.from_now.iso8601
            }
            response_json = json_parse(response.body)
            items = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
            expect(items).to match_array(
              [["wiki_page", @ps_page.id]]
            )
          end

          it "allows unenrolled users to view all_ungraded_todo_items" do
            user_session(user_factory)
            get :index, params: {
              filter: "all_ungraded_todo_items",
              context_codes: [@course2.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 2.weeks.from_now.iso8601
            }
            response_json = json_parse(response.body)
            items = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
            expect(items).to match_array(
              [["wiki_page", @ps_page.id]]
            )
          end

          it "returns forbidden if the course isn't public syllabus" do
            user_session(user_factory)
            get :index, params: {
              filter: "all_ungraded_todo_items",
              context_codes: [@course1.asset_string],
              start_date: 2.weeks.ago.iso8601,
              end_date: 2.weeks.from_now.iso8601
            }
            assert_forbidden
          end
        end

        it "filters out unpublished todo items for students" do
          @course_page.unpublish
          user_session @course1.students.first
          get :index, params: {
            filter: "all_ungraded_todo_items",
            context_codes: [@course1.asset_string, @group.asset_string],
            start_date: 2.weeks.ago.iso8601,
            end_date: 2.weeks.from_now.iso8601
          }
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(items).to match_array(
            [["wiki_page", @group_page.id]]
          )
        end
      end

      context "date sorting" do
        it "returns results in order by date" do
          wiki_page_model(course: @course)
          @page.todo_date = 1.day.from_now
          @page.save!
          @assignment3 = course_assignment
          @assignment3.due_at = 1.week.ago
          @assignment3.save!
          @assignment5 = course_assignment
          @assignment5.due_at = 3.days.from_now
          @assignment5.save!

          get :index
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 5
          expect(response_json.pluck("plannable_id")).to eq [@assignment3.id, @page.id, @assignment5.id, @assignment.id, @assignment2.id]

          get :index, params: { per_page: 2 }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@assignment3.id, @page.id]

          link = Api.parse_pagination_links(response.headers["Link"]).detect { |p| p[:rel] == "next" }
          expect(link[:uri].path).to include "/api/v1/planner/items"
          get :index, params: { per_page: 2, page: link["page"] }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@assignment5.id, @assignment.id]

          link = Api.parse_pagination_links(response.headers["Link"]).detect { |p| p[:rel] == "next" }
          get :index, params: { per_page: 2, page: link["page"] }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@assignment2.id]
        end

        it "behaves consistently with different object types on the same datetime" do
          time = 4.days.from_now
          @assignment.update_attribute(:due_at, time)
          @assignment2.update_attribute(:due_at, time)
          @course.wiki_pages.create!(title: "t1", todo_date: time)
          planner_note_model(todo_date: time)
          @course.wiki_pages.create!(title: "t2", todo_date: time)

          get :index
          response_json = json_parse(response.body)
          original_order = response_json.map { |i| [i["plannable_type"], i["plannable_id"]] }

          get :index, params: { per_page: 3 }
          expect(json_parse(response.body).map { |i| [i["plannable_type"], i["plannable_id"]] }).to eq original_order[0..2]

          next_page = Api.parse_pagination_links(response.headers["Link"]).detect { |p| p[:rel] == "next" }["page"]
          get :index, params: { per_page: 3, page: next_page }
          expect(json_parse(response.body).map { |i| [i["plannable_type"], i["plannable_id"]] }).to eq original_order[3..4]
        end

        it "uses the right bookmarker in different time zones" do
          Account.default.default_time_zone = "America/Denver"
          time = 2.days.from_now
          @assignment.update_attribute(:due_at, time)
          @assignment2.update_attribute(:due_at, time)

          get :index, params: { per_page: 1 }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@assignment.id]

          next_page = Api.parse_pagination_links(response.headers["Link"]).detect { |p| p[:rel] == "next" }["page"]
          get :index, params: { per_page: 1, page: next_page }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@assignment2.id]
        end

        it "returns results in reverse order by date if requested" do
          wiki_page_model(course: @course, todo_date: 1.day.from_now)
          @assignment3 = course_assignment
          @assignment3.due_at = 1.week.ago
          @assignment3.save!
          get :index, params: { order: :desc }
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 4
          expect(response_json.pluck("plannable_id")).to eq [@assignment2.id, @assignment.id, @page.id, @assignment3.id]

          get :index, params: { order: :desc, per_page: 2 }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@assignment2.id, @assignment.id]

          next_page = Api.parse_pagination_links(response.headers["Link"]).detect { |p| p[:rel] == "next" }["page"]
          get :index, params: { order: :desc, per_page: 2, page: next_page }
          expect(json_parse(response.body).pluck("plannable_id")).to eq [@page.id, @assignment3.id]
        end

        it "does not try to compare missing dates" do
          @assignment3 = @course.assignments.create!(submission_types: "online_text_entry")
          # doesn't have a due_at, so it should coalesce to the created_at
          override = @assignment3.assignment_overrides.new(set: @course.default_section)
          override.override_due_at(2.days.from_now)
          override.save!
          @assignment3.submit_homework(@student, submission_type: "online_text_entry", body: "text")
          @assignment3.grade_student @student, grade: 10, grader: @teacher
          get :index
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 3
          expect(response_json.pluck("plannable_id")).to eq [@assignment3.id, @assignment.id, @assignment2.id]
        end

        it "orders with unread items as well" do
          @assignment3 = @course.assignments.create!(submission_types: "online_text_entry")
          @assignment3.unmute!
          override = @assignment3.assignment_overrides.new(set: @course.default_section)
          override.override_due_at(2.days.from_now)
          override.save!

          @assignment3.grade_student @student, grade: 10, grader: @teacher
          @assignment.grade_student @student, grade: 10, grader: @teacher

          get :index, params: { filter: "new_activity" }
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 2
          expect(response_json.pluck("plannable_id")).to eq [@assignment3.id, @assignment.id]
        end

        context "with assignment overrides" do
          before :once do
            course_with_teacher(active_all: true)
            student_in_course(active_all: true)
            @planner_note1 = planner_note_model(user: @student, todo_date: 1.day.ago)
            @planner_note2 = planner_note_model(user: @student, todo_date: 1.day.from_now)
          end

          before do
            user_session(@student)
          end

          it "orders assignments with no overrides correctly" do
            assignment1 = assignment_model(course: @course, due_at: Time.zone.now)
            assignment2 = assignment_model(course: @course, due_at: 2.days.from_now)
            SubmissionLifecycleManager.recompute_course(@course, run_immediately: true)

            get :index, params: { start_date: 2.weeks.ago.iso8601, end_date: 2.weeks.from_now.iso8601 }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 4
            expect(response_json.pluck("plannable_id")).to eq([@planner_note1.id, assignment1.id, @planner_note2.id, assignment2.id])
          end

          it "orders assignments with overridden due dates correctly" do
            assignment1 = assignment_model(course: @course, due_at: Time.zone.now, only_visible_to_overrides: true)
            assign1_override_due_at = 2.days.ago
            create_adhoc_override_for_assignment(assignment1, @student, { due_at: assign1_override_due_at })
            assignment2 = assignment_model(course: @course, due_at: 2.days.from_now)
            assign2_override_due_at = Time.zone.now
            create_adhoc_override_for_assignment(assignment2, @student, { due_at: assign2_override_due_at })
            SubmissionLifecycleManager.recompute_course(@course, run_immediately: true)

            get :index, params: { start_date: 2.weeks.ago.iso8601, end_date: 2.weeks.from_now.iso8601 }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 4
            expect(response_json.pluck("plannable_id")).to eq([assignment1.id, @planner_note1.id, assignment2.id, @planner_note2.id])
          end

          it "orders ungraded quizzes with overridden due dates correctly" do
            quiz1 = @course.quizzes.create!(quiz_type: "practice_quiz", due_at: Time.zone.now).publish!
            quiz1_override_due_at = 2.days.ago
            create_adhoc_override_for_assignment(quiz1, @student, { due_at: quiz1_override_due_at })
            quiz2 = @course.quizzes.create!(quiz_type: "practice_quiz", due_at: 2.days.from_now).publish!
            quiz2_override_due_at = Time.zone.now
            create_adhoc_override_for_assignment(quiz2, @student, { due_at: quiz2_override_due_at })

            get :index, params: { start_date: 2.weeks.ago.iso8601, end_date: 2.weeks.from_now.iso8601 }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 4
            expect(response_json.pluck("plannable_id")).to eq([quiz1.id, @planner_note1.id, quiz2.id, @planner_note2.id])
          end

          it "orders mastery path wiki_pages by todo date if applied" do
            page1 = wiki_page_model(course: @course, todo_date: 2.days.ago)
            wiki_page_assignment_model(course: @course)
            @page.todo_date = Time.zone.now
            @page.save!
            SubmissionLifecycleManager.recompute_course(@course, run_immediately: true)

            get :index, params: { start_date: 2.weeks.ago.iso8601, end_date: 2.weeks.from_now.iso8601 }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 4
            expect(response_json.pluck("plannable_id")).to eq([page1.id, @planner_note1.id, @page.id, @planner_note2.id])
          end
        end
      end

      context "with user id" do
        it "allows a student to query her own planner items" do
          get :index, params: { user_id: "self", per_page: 1 }
          expect(response).to be_successful
          link = Api.parse_pagination_links(response.headers["Link"]).detect { |p| p[:rel] == "next" }
          expect(link[:uri].path).to include "/api/v1/users/self/planner/items"
        end

        it "does not allow a user to query another user's planner items" do
          rando = user_with_pseudonym
          user_session(rando)
          get :index, params: { user_id: @student.to_param, per_page: 1 }
          expect(response).to be_unauthorized
        end
      end

      context "cross-sharding" do
        specs_require_sharding

        before :once do
          @original_course = @course
          @shard1.activate do
            @another_account = Account.create!
            @another_course = @another_account.courses.create!(id: @course.local_id, workflow_state: "available")
          end
        end

        it "ignores shards other than the current account's" do
          @shard1.activate do
            @another_assignment = @another_course.assignments.create!(title: "title", due_at: 1.day.from_now)
            @student = user_with_pseudonym(active_all: true, account: @another_account)
            @another_course.enroll_student(@student, enrollment_state: "active")
            group_with_user(active_all: true, user: @student, context: @another_course)
            @group.wiki_pages.create!(title: "Page", todo_date: Time.zone.now)
          end
          group_with_user(active_all: true, user: @student, context: @course)
          page = @group.wiki_pages.create!(title: "Page", todo_date: Time.zone.now)
          @course.enroll_student(@student, enrollment_state: "active")
          user_session(@student)

          get :index
          response_json = json_parse(response.body)
          expect(response_json.pluck("plannable_id")).to eq [page.id, @assignment.id, @assignment2.id]
        end

        it "returns all_ungraded_todo_items across shards" do
          @shard1.activate do
            @original_page = @original_course.wiki_pages.create! todo_date: 1.day.from_now, title: "duh"
            @other_page = @another_course.wiki_pages.create! todo_date: 1.day.from_now, title: "uh"
            @another_course.enroll_student(@student).accept!
          end
          user_session @student
          get :index, params: {
            filter: "all_ungraded_todo_items",
            context_codes: [@original_course.asset_string, @another_course.asset_string],
            start_date: 2.weeks.ago.iso8601,
            end_date: 2.weeks.from_now.iso8601
          }
          json = json_parse(response.body)
          items = json.map { |i| [i["plannable_type"], i["plannable_id"]] }
          expect(items).to match_array(
            [["wiki_page", @original_page.id],
             ["wiki_page", @other_page.id]]
          )
        end

        it "still works with context code if the student is from another shard" do
          @shard1.activate do
            @cs_student = user_factory(active_all: true, account: Account.create!)
            @original_course.enroll_user(@cs_student, "StudentEnrollment", enrollment_state: "active")
            planner_note_model(course: @original_course, user: @cs_student)
          end
          group_category(context: @original_course)
          @group = @group_category.groups.create!(context: @original_course)
          @group.add_user(@cs_student, "accepted")
          @group_assignment = @original_course.assignments.create!(group_category: @group_category, due_at: 1.day.from_now)
          @original_page = @original_course.wiki_pages.create! todo_date: 1.day.from_now, title: "duh"

          user_session(@cs_student)

          get :index, params: { context_codes: [@original_course.asset_string, @group.asset_string, @cs_student.asset_string] }
          json = json_parse(response.body)
          expect(json.pluck("plannable_id")).to match_array([
                                                              @planner_note.id, @group_assignment.id, @original_page.id
                                                            ])
        end
      end

      context "pagination" do
        let(:per_page) { 5 }

        def test_page(bookmark = nil)
          opts = { per_page: 5 }
          opts.merge(page: bookmark) if bookmark.present?

          page =  get :index, params: opts
          links = Api.parse_pagination_links(page.headers["Link"])
          response_json = json_parse(page.body)
          expect(response_json.length).to eq 5
          ids = response_json.pluck("plannable_id")
          expected_ids = []
          5.times { |i| expected_ids << @assignments[i].id }
          expect(ids).to eq expected_ids

          links.detect { |l| l[:rel] == "next" }["page"]
        end

        before :once do
          @assignments = []
          20.downto(0) do |i|
            asg = course_assignment
            asg.due_at = i.days.ago
            asg.save!
            @assignments << asg
          end
        end

        it "adheres to per_page" do
          get :index, params: { per_page: 2 }
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 2
          expect(response_json.pluck("plannable_id")).to eq [@assignments[0].id, @assignments[1].id]
        end

        it "paginates results in correct order" do
          next_page = ""
          10.times do
            next_page = test_page(next_page)
          end
        end

        it "includes link headers in cached response" do
          enable_cache
          next_link = test_page
          expect(next_link).not_to be_nil
          next_link = test_page
          expect(next_link).not_to be_nil
        end
      end

      context "with assignment overrides" do
        it "generates bookmarks using cached_due_date from overrides, not base due_at" do
          # Create extra students to trigger bug with multiple submissions
          4.times { |i| @course.enroll_student(User.create!(name: "Extra Student #{i + 2}"), enrollment_state: "active") }

          # Page 1 assignments: Due 50-51 days from now
          assignments_page1 = [50, 51].map do |day|
            @course.assignments.create!(title: "Page 1 Day #{day}",
                                        due_at: day.days.from_now,
                                        workflow_state: "published",
                                        submission_types: "online_text_entry")
          end

          # Assignment with override: Base due 40 days (early), override 52 days (sorts to end of page 1)
          assignment_with_override = @course.assignments.create!(
            title: "Assignment with Override",
            due_at: 40.days.from_now,
            workflow_state: "published",
            submission_types: "online_text_entry"
          )
          override = assignment_with_override.assignment_overrides.create!(
            set_type: "ADHOC", due_at: 52.days.from_now, due_at_overridden: true
          )
          override.assignment_override_students.create!(user: @student)

          # Page 2 assignments: Due 55-56 days from now
          assignments_page2 = [55, 56].map do |day|
            @course.assignments.create!(title: "Page 2 Day #{day}",
                                        due_at: day.days.from_now,
                                        workflow_state: "published",
                                        submission_types: "online_text_entry")
          end

          SubmissionLifecycleManager.recompute_course(
            @course,
            assignments: assignments_page1.map(&:id) + [assignment_with_override.id] + assignments_page2.map(&:id),
            run_immediately: true
          )

          # PAGE 1: Should contain assignments 1-2 and assignment with override
          get :index, params: { start_date: 35.days.from_now.iso8601, end_date: 70.days.from_now.iso8601, per_page: 3 }

          page1 = json_parse(response.body)
          expect(page1.length).to eq(3)
          expect(page1.map { |i| i["plannable"]["id"] }).to match_array(assignments_page1.map(&:id) + [assignment_with_override.id])

          bookmark = Api.parse_pagination_links(response.headers["Link"]).detect { |l| l[:rel] == "next" }["page"]

          # PAGE 2: Should only contain page 2 assignments (bug: if bookmark uses base due_at, page 1 assignments reappear)
          get :index, params: { start_date: 35.days.from_now.iso8601, end_date: 70.days.from_now.iso8601, per_page: 3, page: bookmark }

          expect(json_parse(response.body).map { |i| i["plannable"]["id"] }).to match_array(assignments_page2.map(&:id))
        end
      end

      context "peer_reviews pagination" do
        let(:per_page) { 5 }

        before do
          user_session(@user_student)
        end

        before :once do
          @user_student = course_with_student(course: @course, active_all: true).user

          @assessment_requests = []
          @reviewees = []

          assignment = assignment_model(
            course: @course,
            peer_reviews: true,
            due_at: 2.days.from_now,
            peer_reviews_due_at: 1.day.from_now
          )

          21.times do
            reviewee = course_with_student(course: @course, active_all: true).user
            @reviewees << reviewee

            submission = submission_model(assignment:, user: @student)
            assessor_submission = assignment.submit_homework(@student, submission_type: "online_text_entry", body: "text")

            assessment_request = AssessmentRequest.create!(
              assessor: @user_student,
              assessor_asset: assessor_submission,
              asset: submission,
              user: reviewee
            )

            @assessment_requests << assessment_request
          end
        end

        it "paginates results in correct order" do
          collected_ids = []
          next_page = nil

          5.times do
            opts = { per_page: }
            opts[:page] = next_page if next_page.present?

            get :index, params: opts
            response_json = json_parse(response.body)
            peer_reviews = response_json.select { |i| i["plannable_type"] == "assessment_request" }

            collected_ids.concat(peer_reviews.pluck("plannable_id"))

            links = Api.parse_pagination_links(response.headers["Link"])
            next_link = links&.detect { |l| l[:rel] == "next" }

            next_page = next_link["page"] if next_link
          end

          # Verify we got all assessment_requests (order may vary)
          expect(collected_ids).to match_array(@assessment_requests.map(&:id))
        end
      end

      context "re-viewing the index with caching" do
        before do
          enable_cache
          @start_date = 2.weeks.ago.iso8601
          @end_date = 2.weeks.from_now.iso8601
        end

        it "shows new activity when a new submission comment has been created" do
          @assignment.submit_homework(@student, { url: "http://www.instructure.com/" })
          submission = @assignment.submissions.find_by(user: @student)
          get :index, params: { start_date: @start_date, end_date: @end_date }
          assign_json = json_parse(response.body).find { |j| j["plannable_id"] == @assignment.id && j["plannable_type"] == "assignment" }
          expect(assign_json["new_activity"]).to be false

          submission.submission_comments.create!(author: @teacher, comment: "hi")
          @student.reload
          get :index, params: { start_date: @start_date, end_date: @end_date }
          assign_json = json_parse(response.body).find { |j| j["plannable_id"] == @assignment.id && j["plannable_type"] == "assignment" }
          expect(assign_json["new_activity"]).to be true
        end

        it "does not show new activity when a new submission comment has been viewed" do
          @assignment.submit_homework(@student, { url: "http://www.instructure.com/" })
          submission = @assignment.submissions.find_by(user: @student)
          submission.submission_comments.create!(author: @teacher, comment: "hi")
          @student.reload
          get :index, params: { start_date: @start_date, end_date: @end_date }
          assign_json = json_parse(response.body).find { |j| j["plannable_id"] == @assignment.id && j["plannable_type"] == "assignment" }
          expect(assign_json["new_activity"]).to be true

          submission.reload.mark_item_read("comment")
          get :index, params: { start_date: @start_date, end_date: @end_date }
          assign_json = json_parse(response.body).find { |j| j["plannable_id"] == @assignment.id && j["plannable_type"] == "assignment" }
          expect(assign_json["new_activity"]).to be false
        end
      end

      context "new activity filter" do
        it "returns newly graded items" do
          @assignment.grade_student @student, grade: 10, grader: @teacher
          get :index, params: { filter: "new_activity" }
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 1
          expect(response_json.first["plannable"]["id"]).to eq @assignment.id
        end

        it "returns items with new submission comments" do
          @sub = @assignment2.submit_homework(@student)
          @sub.add_comment(comment: "hello", author: @teacher)
          get :index, params: { filter: "new_activity" }
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 1
          expect(response_json.first["plannable"]["id"]).to eq @assignment2.id
        end

        it "returns items with new submission comments with html tags if use_html_comments is true" do
          @sub = @assignment2.submit_homework(@student)
          @sub.add_comment(comment: "<div>hello</div>", author: @teacher)
          get :index, params: { filter: "new_activity", use_html_comment: true }
          response_json = json_parse(response.body)
          expect(response_json.first["submissions"]["feedback"]["comment"]).to eq("<div>hello</div>")
        end

        it "returns items with new submission comments without html tags if use_html_comments is false" do
          @sub = @assignment2.submit_homework(@student)
          @sub.add_comment(comment: "<div>hello</div>", author: @teacher)
          get :index, params: { filter: "new_activity" }
          response_json = json_parse(response.body)
          expect(response_json.first["submissions"]["feedback"]["comment"]).to eq("hello")
        end

        it "marks submitted stuff within start and end dates" do
          @assignment4 = @course.assignments.create!(submission_types: "online_text_entry", due_at: 4.weeks.from_now)
          @assignment5 = @course.assignments.create!(submission_types: "online_text_entry", due_at: 4.weeks.ago)
          @assignment4.submit_homework(@student, submission_type: "online_text_entry")
          @assignment5.submit_homework(@student, submission_type: "online_text_entry")
          get :index, params: { start_date: 5.weeks.ago.to_date.to_s, end_date: 5.weeks.from_now.to_date.to_s }
          response_json = json_parse(response.body)
          found_assignment_4 = false
          found_assignment_5 = false
          response_json.each do |this_response|
            if this_response["plannable_id"] == @assignment4.id
              found_assignment_4 = true
              expect(this_response["submissions"]["submitted"]).to be true
            end
            if this_response["plannable_id"] == @assignment5.id
              found_assignment_5 = true
              expect(this_response["submissions"]["submitted"]).to be true
            end
          end
          # Make sure these two assignments were actually found and their
          # associated expectations run
          expect(found_assignment_4).to be true
          expect(found_assignment_5).to be true
        end

        it "does not return things from other courses" do
          course_with_student(active_all: true) # another course
          other_assignment = course_assignment
          other_sub = other_assignment.submit_homework(@student)
          other_sub.submission_comments.create!(comment: "hellooo", author: @teacher)
          ContentParticipation.delete_all

          get :index, params: { filter: "new_activity" }
          response_json = json_parse(response.body)
          expect(response_json).to be_empty
        end

        context "date range" do
          it "does not return items before the specified start_date" do
            @assignment.update!(due_at: 1.week.ago)
            @assignment.grade_student @student, grade: 10, grader: @teacher
            get :index, params: { filter: "new_activity", start_date: 1.week.from_now.to_date.to_s }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 0
          end

          it "does not return items after the specified end_date" do
            @assignment.update!(due_at: 1.week.from_now)
            @assignment.grade_student @student, grade: 10, grader: @teacher
            get :index, params: { filter: "new_activity", end_date: 1.week.ago.to_date.to_s }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 0
          end

          it "returns items within the start_date and end_date" do
            @assignment.update!(due_at: Time.zone.now)
            @assignment.grade_student @student, grade: 10, grader: @teacher
            get :index, params: { filter: "new_activity",
                                  start_date: 1.week.ago.to_date.to_s,
                                  end_date: 1.week.from_now.to_date.to_s }
            response_json = json_parse(response.body)
            expect(response_json.length).to eq 1
            expect(response_json.pluck("plannable_id")).to include @assignment.id
          end
        end

      end

      context "date ranges" do
        let(:start_date) { Time.zone.parse("2020-01-1T00:00:00") }
        let(:end_date) { Time.parse("2020-01-1T23:59:59Z") }

        it "only returns items between (inclusive) the specified dates" do
          pn = planner_note_model(course: @course, todo_date: end_date)
          planner_note_model(course: @course, todo_date: end_date + 1.second)
          get :index, params: { start_date: start_date.iso8601, end_date: end_date.iso8601 }
          response_json = json_parse(response.body)
          expect(response_json.length).to eq 1
          note = response_json.detect { |i| i["plannable_type"] == "planner_note" }
          expect(note["plannable"]["title"]).to eq pn.title
        end
      end

      context "peer_review_allocation_and_grading FF" do
        before :once do
          course_with_student(active_all: true)
          @course.enable_feature!(:peer_review_allocation_and_grading)
          @parent_assignment = @course.assignments.create!(
            title: "Assignment with Peer Review",
            peer_reviews: true,
            due_at: 1.week.from_now
          )
          @peer_review_sub = PeerReviewSubAssignment.create!(
            parent_assignment: @parent_assignment,
            title: "Assignment with Peer Review Peer Review (2)",
            due_at: 2.weeks.from_now
          )
        end

        before do
          user_session(@student)
        end

        it "includes peer review sub-assignments from courses with FF enabled" do
          get :index
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).to include ["peer_review_sub_assignment", @peer_review_sub.id]
        end

        it "does not include peer review sub-assignments from courses with FF disabled" do
          @course.disable_feature!(:peer_review_allocation_and_grading)
          get :index
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).not_to include ["peer_review_sub_assignment", @peer_review_sub.id]
        end

        it "excludes AssessmentRequest when PeerReviewSubAssignment exists" do
          reviewee = course_with_student(course: @course, active_all: true).user
          submission = submission_model(assignment: @parent_assignment, user: reviewee)
          assessor_submission = @parent_assignment.submit_homework(@student, submission_type: "online_text_entry", body: "text")
          assessment_request = AssessmentRequest.create!(
            assessor: @student,
            assessor_asset: assessor_submission,
            asset: submission,
            user: reviewee,
            peer_review_sub_assignment: @peer_review_sub
          )

          get :index
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).to include ["peer_review_sub_assignment", @peer_review_sub.id]
          expect(items).not_to include ["assessment_request", assessment_request.id]
        end

        it "includes AssessmentRequest when FF is disabled (no PeerReviewSubAssignment)" do
          @course.disable_feature!(:peer_review_allocation_and_grading)
          @peer_review_sub.destroy

          assessor_student = @student
          reviewee = course_with_student(course: @course, active_all: true).user
          submission = submission_model(assignment: @parent_assignment, user: reviewee)
          assessor_submission = @parent_assignment.submit_homework(assessor_student, submission_type: "online_text_entry", body: "text")
          assessment_request = AssessmentRequest.create!(
            assessor: assessor_student,
            assessor_asset: assessor_submission,
            asset: submission,
            user: reviewee
          )

          get :index
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).to include ["assessment_request", assessment_request.id]
        end

        it "excludes AssessmentRequest with peer_review_sub_assignment_id only when FF is enabled" do
          assessor_student = @student
          reviewee = course_with_student(course: @course, active_all: true).user
          submission = submission_model(assignment: @parent_assignment, user: reviewee)
          assessor_submission = @parent_assignment.submit_homework(assessor_student, submission_type: "online_text_entry", body: "text")
          assessment_request = AssessmentRequest.create!(
            assessor: assessor_student,
            assessor_asset: assessor_submission,
            asset: submission,
            user: reviewee,
            peer_review_sub_assignment: @peer_review_sub
          )

          @course.disable_feature!(:peer_review_allocation_and_grading)

          get :index
          response_json = json_parse(response.body)
          items = response_json.map { |i| [i["plannable_type"], i["plannable"]["id"]] }
          expect(items).to include ["assessment_request", assessment_request.id]
        end

        it "returns correct html_url pointing to peer reviews page" do
          get :index
          response_json = json_parse(response.body)
          peer_review_item = response_json.detect { |i| i["plannable_type"] == "peer_review_sub_assignment" }
          expect(peer_review_item["html_url"]).to match "/courses/#{@course.id}/assignments/#{@parent_assignment.id}/peer_reviews"
        end
      end

      context "inactive enrollment filtering" do
        before :once do
          @inactive_course = course_factory(active_all: true)
          @inactive_enrollment = @inactive_course.enroll_student(@student, enrollment_state: "active")
          @inactive_assignment = @inactive_course.assignments.create!(
            title: "Inactive Course Assignment",
            due_at: 1.week.from_now
          )
        end

        it "excludes assignments from courses where enrollment is deactivated" do
          @inactive_enrollment.deactivate
          @student.reload

          get :index, params: { start_date: Time.zone.now.iso8601, end_date: 2.weeks.from_now.iso8601 }
          response_json = json_parse(response.body)
          assignment_ids = response_json.select { |i| i["plannable_type"] == "assignment" }.pluck("plannable_id")

          expect(assignment_ids).not_to include(@inactive_assignment.id)
        end
      end

      context "ADHOC override due date" do
        it "uses cachedDueDate from ADHOC override as the plannable_date" do
          base_due = 30.days.from_now
          override_due = 45.days.from_now

          assignment = @course.assignments.create!(
            title: "Override Due Date Assignment",
            due_at: base_due,
            workflow_state: "published",
            submission_types: "online_text_entry"
          )
          override = assignment.assignment_overrides.create!(
            set_type: "ADHOC",
            due_at: override_due,
            due_at_overridden: true
          )
          override.assignment_override_students.create!(user: @student)

          SubmissionLifecycleManager.recompute_course(@course, assignments: [assignment.id], run_immediately: true)

          get :index, params: { start_date: 25.days.from_now.iso8601, end_date: 50.days.from_now.iso8601 }
          response_json = json_parse(response.body)
          item = response_json.find { |i| i["plannable_id"] == assignment.id }

          expect(item).not_to be_nil
          cached_due = @student.submissions.find_by(assignment_id: assignment.id).cached_due_date
          expect(item["plannable_date"]).to eq(cached_due.iso8601)
        end
      end
    end
  end

end
