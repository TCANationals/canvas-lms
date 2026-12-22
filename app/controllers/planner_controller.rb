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

# @API Planner
#
# API for listing learning objects to display on the student planner

class PlannerController < ApplicationController
  include Api::V1::PlannerItem

  skip_before_action :require_user, if: :public_access?
  before_action :check_limited_access_for_students, only: %i[index]
  before_action :set_user
  before_action :set_date_range
  before_action :set_params, only: [:index]

  attr_reader :start_date,
              :end_date,
              :page,
              :per_page,
              :include_concluded

  # @API List planner items
  #
  # Retrieve the paginated list of objects to be shown on the planner for the
  # current user with the associated planner override to override an item's
  # visibility if set.
  #
  # @argument start_date [Date]
  #   Only return items starting from the given date.
  #   The value should be formatted as: yyyy-mm-dd or ISO 8601 YYYY-MM-DDTHH:MM:SSZ.
  #
  # @argument end_date [Date]
  #   Only return items up to the given date.
  #   The value should be formatted as: yyyy-mm-dd or ISO 8601 YYYY-MM-DDTHH:MM:SSZ.
  #
  # @argument context_codes[] [String]
  #   List of context codes of courses and/or groups whose items you want to see.
  #   If not specified, defaults to all contexts associated to the current user.
  #   Note that concluded courses will be ignored unless specified in the includes[]
  #   parameter. The format of this field is the context type, followed by an underscore,
  #   followed by the context id. For example: course_42, group_123
  #
  # @argument filter [String, "new_activity"]
  #   Only return items that have new or unread activity
  #
  # @argument filter [String, "incomplete_items"]
  #   Only return items that are not completed (excludes items with planner_override.marked_complete = true or submitted assignments)
  #
  # @argument filter [String, "complete_items"]
  #   Only return items that are completed (includes items with planner_override.marked_complete = true or submitted assignments)
  #
  # @example_response
  #  [
  #   {
  #     "context_type": "Course",
  #     "course_id": 1,
  #     "planner_override": {
  #         "id": 3,
  #         "plannable_type": "Assignment",
  #         "plannable_id": 1,
  #         "user_id": 2,
  #         "workflow_state": "active",
  #         "marked_complete": true, // A user-defined setting for marking items complete in the planner
  #         "dismissed": false, // A user-defined setting for hiding items from the opportunities list
  #         "deleted_at": null,
  #         "created_at": "2017-05-18T18:35:55Z",
  #         "updated_at": "2017-05-18T18:35:55Z"
  #     },
  #     "submissions": { // The status as it pertains to the current user
  #       "excused": false,
  #       "graded": false,
  #       "late": false,
  #       "missing": true,
  #       "needs_grading": false,
  #       "with_feedback": false
  #     },
  #     "plannable_id": "456",
  #     "plannable_type": "assignment",
  #     "plannable": { ... assignment object ...  },
  #     "html_url": "http://canvas.instructure.com/courses/1/assignments/1#submit"
  #   },
  #   {
  #     "planner_override": null,
  #     "submissions": false, // false if no associated assignment exists for the plannable item
  #     "plannable_id": "789",
  #     "plannable_type": "planner_note",
  #     "plannable": {
  #       "id": 1,
  #       "todo_date": "2017-05-30T06:00:00Z",
  #       "title": "hello",
  #       "details": "world",
  #       "user_id": 2,
  #       "course_id": null,
  #       "workflow_state": "active",
  #       "created_at": "2017-05-30T16:29:04Z",
  #       "updated_at": "2017-05-30T16:29:15Z"
  #     },
  #     "html_url": "http://canvas.instructure.com/api/v1/planner_notes.1"
  #   }
  #  ]
  def index
    GuardRail.activate(:secondary) do
      # fetch a meta key so we can invalidate just this info and not the whole of the user's cache
      planner_overrides_meta_key = get_planner_cache_id(@current_user)

      composite_cache_key = ["planner_items3",
                             planner_overrides_meta_key,
                             page,
                             params[:filter],
                             Digest::MD5.hexdigest(default_opts.to_s),
                             @context_codes,
                             contexts_cache_key].cache_key
      if stale?(etag: composite_cache_key, template: false)
        items_response = Rails.cache.fetch(composite_cache_key, expires_in: 1.week) do
          items = collection_for_filter(params[:filter])
          items = Api.paginate(items, self, params.key?(:user_id) ? api_v1_user_planner_items_url : api_v1_planner_items_url)
          use_html_comment = params[:use_html_comment] || false
          {
            json: planner_items_json(items, @user, session, { due_after: start_date, due_before: end_date, use_html_comment: }),
            link: response.headers["Link"].to_s,
          }
        end

        response.headers["Link"] = items_response[:link]
        render json: items_response[:json]
      end
    end
  end

  private

  def apply_completion_filter(scope, user, completion_filter)
    case completion_filter
    when :incomplete
      scope.incomplete_for_planner(user)
    when :complete
      scope.complete_for_planner(user)
    else
      scope
    end
  end

  def set_user
    if params.key?(:user_id)
      @user = api_find(User, params[:user_id])
      render_unauthorized_action unless @user == @current_user
    else
      @user = @current_user
    end
  end

  def public_access?
    # this is for things that are visible on courses with a public syllabus
    params[:filter] == "all_ungraded_todo_items"
  end

  def collection_for_filter(filter)
    case filter
    when "new_activity"
      unread_items
    when "incomplete_items"
      planner_items(completion_filter: :incomplete)
    when "complete_items"
      planner_items(completion_filter: :complete)
    when "ungraded_todo_items"
      ungraded_todo_items
    when "all_ungraded_todo_items"
      all_ungraded_todo_items
    else
      planner_items
    end
  end

  def planner_items(completion_filter: nil)
    collections = [assignment_collection(completion_filter:),
                   ungraded_quiz_collection(completion_filter:),
                   planner_note_collection(completion_filter:),
                   page_collection(completion_filter:),
                   calendar_events_collection(completion_filter:),
                   peer_reviews_collection(completion_filter:),
                   peer_review_sub_assignment_collection(completion_filter:)]
    BookmarkedCollection.merge(*collections)
  end

  def unread_items
    BookmarkedCollection.merge(unread_assignment_collection)
  end

  def ungraded_todo_items
    BookmarkedCollection.merge(page_collection)
  end

  # returns all pages in supplied contexts with todo dates (no needing-viewing filter)
  def all_ungraded_todo_items
    @unpub_contexts, @pub_contexts = @contexts.partition { |c| c.grants_right?(@user, :view_unpublished_items) }
    collections = []
    wiki_page_todo_scopes.each_with_index do |scope, i|
      collections << item_collection("pages_#{i}", scope, WikiPage, [:todo_date, :created_at], :id)
    end
    BookmarkedCollection.merge(*collections)
  end

  def assignment_collection(completion_filter: nil)
    viewing = @user.assignments_for_student("viewing", **default_opts)
                   .preload(:quiz, :wiki_page)
    viewing = apply_completion_filter(viewing, @user, completion_filter)
    item_collection("viewing",
                    viewing,
                    Assignment,
                    [{ submissions: :cached_due_date }, :due_at, :created_at],
                    :id)
  end

  def peer_review_sub_assignment_collection(completion_filter: nil)
    scope = @user.assignments_for_student("viewing", is_peer_review_sub_assignment: true, **default_opts)
                 .preload(:parent_assignment)
    scope = apply_completion_filter(scope, @user, completion_filter)
    item_collection("peer_review_sub_assignment_viewing",
                    scope,
                    PeerReviewSubAssignment,
                    [{ submissions: :cached_due_date }, :due_at, :created_at],
                    :id)
  end

  def ungraded_quiz_collection(completion_filter: nil)
    scope = @user.ungraded_quizzes(**default_opts)
    scope = apply_completion_filter(scope, @user, completion_filter)
    item_collection("ungraded_quizzes",
                    scope,
                    Quizzes::Quiz,
                    %i[user_due_date due_at created_at],
                    :id)
  end

  def unread_assignment_collection
    assign_scope = Assignment.active.where(context_type: "Course", context_id: @local_course_ids)
    # we can assume content participations because they're automatically created when comments
    # are made - see SubmissionComment#update_participation
    scope = assign_scope.where("assignments.muted IS NULL OR NOT assignments.muted")
                        .joins(submissions: :content_participations)
                        .where(content_participations: { user_id: @user, workflow_state: "unread" })
                        .due_between_for_user(start_date, end_date, @user)

    item_collection("unread_assignment_submissions",
                    scope,
                    Assignment,
                    [{ submissions: :cached_due_date }, :due_at, :created_at],
                    :id)
  end

  def planner_note_collection(completion_filter: nil)
    user = @local_user_ids.presence || @user
    shard = @local_user_ids.present? ? Shard.shard_for(@local_user_ids.first) : @user.shard # TODO: fix to span multiple shards if needed
    course_ids = @course_ids.map { |id| Shard.relative_id_for(id, @user.shard, shard) }
    course_ids += [nil] if @user_ids.present?
    scope = shard.activate { PlannerNote.active.where(user:, todo_date: @start_date..@end_date, course_id: course_ids) }
    scope = apply_completion_filter(scope, user, completion_filter)
    item_collection("planner_notes",
                    scope,
                    PlannerNote,
                    [:todo_date, :created_at],
                    :id)
  end

  def page_collection(completion_filter: nil)
    scope = @user.wiki_pages_needing_viewing(**default_opts.except(:include_locked))
    scope = apply_completion_filter(scope, @user, completion_filter)
    item_collection("pages",
                    scope,
                    WikiPage,
                    [:todo_date, :created_at],
                    :id)
  end

  def peer_reviews_collection(completion_filter: nil)
    scope = @user.submissions_needing_peer_review(**default_opts.except(:include_locked))

    # Exclude AssessmentRequests that have non-null peer_review_sub_assignment_id
    # in courses where peer_review_allocation_and_grading feature is enabled
    # (those are handled in peer_review_sub_assignment_collection)
    if @course_ids.present?
      courses_with_feature = Course.where(id: @course_ids)
                                   .select { |c| c.feature_enabled?(:peer_review_allocation_and_grading) }
                                   .pluck(:id)
      if courses_with_feature.present?
        scope = scope.where.not(
          "peer_review_sub_assignment_id IS NOT NULL AND submissions.course_id IN (?)",
          courses_with_feature
        )
      end
    end

    scope = apply_completion_filter(scope, @user, completion_filter)
    item_collection("peer_reviews",
                    scope,
                    AssessmentRequest,
                    [{ submission: { assignment: :peer_reviews_due_at } },
                     { assessor_asset: :cached_due_date },
                     :created_at],
                    :id)
  end

  def item_collection(label, scope, base_model, *order_by)
    descending = params[:order] == "desc"
    bookmarker = Plannable::Bookmarker.new(base_model, descending, *order_by)
    [label, BookmarkedCollection.wrap(bookmarker, scope)]
  end

  def set_date_range
    @start_date, @end_date = if [params[:start_date], params[:end_date]].all?(&:blank?)
                               [2.weeks.ago.beginning_of_day,
                                2.weeks.from_now.beginning_of_day]
                             else
                               [params[:start_date], params[:end_date]]
                             end
    # Since a range is needed, set values that weren't passed to a date
    # in the far past/future as to get all values before or after whichever
    # date was passed
    @start_date = formatted_planner_date("start_date", @start_date, 10.years.ago.beginning_of_day)
    @end_date = formatted_planner_date("end_date", @end_date, 10.years.from_now.beginning_of_day)
  rescue InvalidDates => e
    render json: { errors: e.message.as_json }, status: :bad_request
  end

  def set_params
    includes = Array.wrap(params[:include]) & %w[concluded all_courses]
    @per_page = params[:per_page] || 50
    @page = params[:page] || "first"
    @include_concluded = includes.include? "concluded"
    @include_all_courses = includes.include? "all_courses"
    @include_context_codes = params[:context_codes].present? && !params[:context_codes].nil?

    # for specs, that do multiple requests in a single spec, we have to reset these ivars
    @course_ids = @group_ids = @user_ids = nil
    if @include_context_codes || @include_all_courses
      context_codes = Array(params[:context_codes])
      if !@include_context_codes && @include_all_courses
        @user.shard.activate do
          course_ids = @user.course_ids_for_todo_lists(:student, include_concluded:)
          context_codes = course_ids.map { |id| "course_#{id}" }
          context_codes << @user.asset_string
          group_ids = @user.group_ids_for_todo_lists
          context_codes.concat(group_ids.map { |id| "group_#{id}" })
        end
      end
      context_ids = ActiveRecord::Base.parse_asset_string_list(context_codes)
      @course_ids = context_ids["Course"] || []
      @group_ids = context_ids["Group"] || []
      @user_ids = context_ids["User"] || []
      # needed for all_ungraded_todo_items, but otherwise we don't need to load the actual
      # objects
      @contexts = Context.find_all_by_asset_string(context_ids) if public_access?

    end

    # make IDs relative to the user's shard
    @course_ids, @group_ids, @user_ids = transpose_ids(Shard.current, @user.shard) if @user

    (@user&.shard || Shard.current).activate do
      original_course_ids = @course_ids || []
      original_group_ids = @group_ids || []
      original_user_ids = @user_ids || []
      if @user
        @course_ids = @user.course_ids_for_todo_lists(:student, course_ids: @course_ids, include_concluded:)
        @group_ids = @user.group_ids_for_todo_lists(group_ids: @group_ids)
        @user_ids ||= [@user.id]
        @user_ids &= [@user.id]
      else
        @course_ids = @group_ids = @user_ids = []
      end

      # fetch all the objects they requested that weren't immediately available;
      # we need to do a deep permissions check on them
      contexts_to_check_permissions = ActiveRecord::Base.find_all_by_asset_string(
        "Course" => original_course_ids - @course_ids,
        "Group" => original_group_ids - @group_ids,
        "User" => original_user_ids - @user_ids,
      )

      perms = public_access? ? [:read, :read_syllabus] : [:read]

      return render_json_unauthorized unless contexts_to_check_permissions.all? do |context|
        next unless context.grants_any_right?(@user, session, *perms)

        # as we verify access to the missing requested objects, we add them back in to
        # the valid array
        array = case context
                when Course then @course_ids
                when Group then @group_ids
                when User then @user_ids
                end
        array << context.id
      end
    end

    @local_course_ids, @local_group_ids, @local_user_ids = transpose_ids(@user&.shard || Shard.current, Shard.current)

    @context_codes = @local_course_ids.map { |id| "course_#{id}" }
    @context_codes.concat(@local_group_ids.map { |id| "group_#{id}" })
    @context_codes.concat(@local_user_ids.map { |id| "user_#{id}" })
  end

  def contexts_cache_key
    (Context.last_updated_at(Course => @local_course_ids,
                             User => @local_user_ids,
                             Group => @local_group_ids) ||
      Time.zone.now.beginning_of_day).to_i
  end

  def transpose_ids(source, target)
    return [@course_ids, @group_ids, @user_ids] if source == target

    [@course_ids&.map { |id| Shard.relative_id_for(id, source, target) },
     @group_ids&.map { |id| Shard.relative_id_for(id, source, target) },
     @user_ids&.map { |id| Shard.relative_id_for(id, source, target) }]
  end
  def default_opts
    {
      include_ignored: true,
      include_ungraded: true,
      include_concluded:,
      include_locked: true,
      due_before: end_date,
      due_after: start_date,
      scope_only: true,
      course_ids: @course_ids,
      group_ids: @group_ids,
      limit: per_page.to_i + 1, # needs a + 1 because otherwise folio might think there aren't any more objects
    }
  end

  # return pages of the proper state in @pub_/@unpub_contexts, with todo_date: @start_date..@end_date
  def wiki_page_todo_scopes
    scopes = []
    Shard.partition_by_shard(@pub_contexts) do |contexts|
      scopes << WikiPage.where(todo_date: @start_date..@end_date, context: contexts).active
    end
    Shard.partition_by_shard(@unpub_contexts) do |contexts|
      scopes << WikiPage.where(todo_date: @start_date..@end_date, context: contexts).not_deleted
    end
    scopes
  end
end
