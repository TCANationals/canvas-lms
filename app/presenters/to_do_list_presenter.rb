# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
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

class ToDoListPresenter
  ASSIGNMENT_LIMIT = 100
  VISIBLE_LIMIT = 5

  attr_reader :needs_grading, :needs_submitting

  def initialize(view, user, contexts)
    @view = view
    @user = user
    @contexts = contexts

    if user
      @needs_grading = assignments_needing(:grading)
      @needs_grading.sort_by! { |a| a.due_at || a.updated_at }
      @needs_submitting = assignments_needing(:submitting, include_ungraded: true)
      @needs_submitting += ungraded_quizzes_needing_submitting
      @needs_submitting.sort_by! { |a| a.due_at || a.updated_at }

      # we need a complete list of courses first because we only care about the courses
      # from the assignments involved. not just the contexts handed in.
      deduped_courses = (@needs_grading.map(&:context) + @needs_submitting.map(&:context)).uniq
      course_to_permissions = @user.precalculate_permissions_for_courses(deduped_courses, [:manage_grades])

      @needs_grading = @needs_grading.select do |assignment|
        if course_to_permissions
          course_to_permissions[assignment.context.global_id]&.fetch(:manage_grades, false)
        else
          assignment.context.grants_right?(@user, :manage_grades)
        end
      end
    else
      @needs_grading = []
      @needs_submitting = []
    end
  end

  def assignments_needing(type, opts = {})
    if @user
      @user.send(:"assignments_needing_#{type}", contexts: @contexts, limit: ASSIGNMENT_LIMIT, **opts).map do |assignment|
        AssignmentPresenter.new(@view, assignment, @user, type)
      end
    else
      []
    end
  end

  def ungraded_quizzes_needing_submitting
    @user.ungraded_quizzes(contexts: @contexts, limit: ASSIGNMENT_LIMIT, needing_submitting: true).map do |quiz|
      AssignmentPresenter.new(@view, quiz, @user, :submitting)
    end
  end

  def any_assignments?
    @user && (
      @needs_grading.present? ||
      @needs_submitting.present?
    )
  end

  # False when there's only one context (no point in showing its name beneath each assignment), true otherwise.
  def show_context?
    @contexts.nil? || @contexts.length > 1
  end

  def visible_limit
    VISIBLE_LIMIT
  end

  def hidden_count_for(items)
    if items.length > visible_limit
      items.length - visible_limit
    else
      0
    end
  end

  def hidden_count
    @hidden_count ||= [needs_grading, needs_submitting].sum do |items|
      hidden_count_for(items)
    end
  end

  class AssignmentPresenter
    attr_reader :assignment

    delegate :title, :submission_action_string, :points_possible, :due_at, :updated_at, :context, to: :assignment

    def initialize(view, assignment, user, type)
      @view = view
      @assignment = assignment
      @assignment = @assignment.overridden_for(user) if type == :submitting
      @user = user
      @type = type
    end

    def needs_submitting_icon_data
      @view.icon_data(context: assignment.context, current_user: @user, recent_event: assignment, student_only: true)
    end

    def context_name
      @assignment.context.nickname_for(@user)
    end

    def short_context_name
      @assignment.context.nickname_for(@user, :short_name)
    end

    def needs_grading_count
      @needs_grading_count ||= Assignments::NeedsGradingCountQuery.new([@assignment], @user).count[@assignment.global_id]
    end

    def needs_grading_badge
      if needs_grading_count > 999
        I18n.t("%{more_than}+", more_than: 999)
      else
        needs_grading_count
      end
    end

    def needs_grading_label
      if needs_grading_count > 999
        I18n.t("More than 999 submissions need grading")
      else
        I18n.t({ one: "1 submission needs grading", other: "%{count} submissions need grading" }, count: assignment.needs_grading_count)
      end
    end

    def gradebook_path
      @view.speed_grader_course_gradebook_path(assignment.context_id, assignment_id: assignment.id)
    end

    def assignment_path
      if assignment.is_a?(Quizzes::Quiz)
        @view.course_quiz_path(assignment.context_id, assignment.id)
      else
        @view.course_assignment_path(assignment.context_id, assignment.id)
      end
    end

    def ignore_url
      @view.todo_ignore_api_url(@type, @assignment)
    end

    def ignore_title
      case @type
      when :grading
        I18n.t("Ignore until new submission")
      when :submitting
        I18n.t("Ignore this assignment")
      end
    end

    def ignore_sr_message
      case @type
      when :grading
        I18n.t("Ignore %{item} until new submission", item: title)
      when :submitting
        I18n.t("Ignore %{item}", item: title)
      end
    end

    def ignore_flash_message
      case @type
      when :grading
        I18n.t("This item will reappear when a new submission is made.")
      end
    end

    def formatted_due_date
      @view.due_at(assignment, @user)
    end
  end
end
