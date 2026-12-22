# frozen_string_literal: true

#
# Copyright (C) 2023 - present Instructure, Inc.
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

# @API Learning Object Dates
#
# API for accessing date-related attributes on assignments, quizzes, modules, pages, and files. Note that
# support for files is not yet available.
#
# @model LearningObjectDates
#     {
#       "id": "LearningObjectDates",
#       "description": "",
#       "properties": {
#         "id": {
#           "description": "the ID of the learning object",
#           "example": 4,
#           "type": "integer"
#         },
#         "due_at": {
#           "description": "the due date for the learning object. returns null if not present or applicable. never applicable for pages and files",
#           "example": "2012-07-01T23:59:00-06:00",
#           "type": "datetime"
#         },
#         "lock_at": {
#           "description": "the lock date (learning object is locked after this date). returns null if not present",
#           "example": "2012-07-01T23:59:00-06:00",
#           "type": "datetime"
#         },
#         "unlock_at": {
#           "description": "the unlock date (learning object is unlocked after this date). returns null if not present",
#           "example": "2012-07-01T23:59:00-06:00",
#           "type": "datetime"
#         },
#         "only_visible_to_overrides": {
#           "description": "whether the learning object is only visible to overrides",
#           "example": false,
#           "type": "boolean"
#         },
#         "graded": {
#           "description": "whether the learning object is graded (and thus has a due date)",
#           "example": true,
#           "type": "boolean"
#         },
#         "blueprint_date_locks": {
#           "description": "[exclusive to blueprint child content only] list of lock types",
#           "example": ["due_dates", "availability_dates"],
#           "type": "array",
#           "items": {"type": "string"}
#         },
#         "visible_to_everyone": {
#           "description": "whether the learning object is visible to everyone",
#           "example": true,
#           "type": "boolean"
#         },
#         "overrides": {
#           "description": "paginated list of AssignmentOverride objects",
#           "type": "array",
#           "items": { "$ref": "AssignmentOverride" }
#         },
#         "peer_review_sub_assignment": {
#           "description": "peer review sub assignment details. If a peer review sub assignment exists, it is returned regardless of the Peer Review Allocation and Grading feature state. If no peer review sub assignment exists, the feature must be enabled to receive a null value; otherwise the key is omitted.",
#           "type": "object",
#           "properties": {
#             "id": {"type": "integer"},
#             "due_at": {"type": "datetime"},
#             "unlock_at": {"type": "datetime"},
#             "lock_at": {"type": "datetime"},
#             "only_visible_to_overrides": {"type": "boolean"},
#             "visible_to_everyone": {"type": "boolean"},
#             "overrides": {
#               "description": "paginated list of AssignmentOverride objects specific to the peer review sub assignment",
#               "type": "array",
#               "items": {"$ref": "AssignmentOverride"}
#             }
#           }
#         }
#       }
#     }
class LearningObjectDatesController < ApplicationController
  before_action :require_context
  before_action :check_authorized_action

  include Api::V1::LearningObjectDates
  include Api::V1::Assignment
  include Api::V1::AssignmentOverride
  include SubmittableHelper
  include DifferentiationTag


  # @API Get a learning object's date information
  #
  # Get a learning object's date-related information, including due date, availability dates,
  # override status, and a paginated list of all assignment overrides for the item.
  #
  # @argument include[] [Array]
  #   Array of strings indicating what additional data to include in the response.
  #   Valid values:
  #   - "peer_review": includes peer review sub assignment information and overrides in the response.
  #     If a peer review sub assignment exists, it is returned regardless of the Peer Review
  #     Allocation and Grading feature state. If no peer review sub assignment exists,
  #     the feature must be enabled to receive a null value; otherwise the key is omitted.
  #   - "child_peer_review_override_dates": each assignment override will include a peer_review_dates
  #     field containing the matched peer review override data (id, due_at, unlock_at, lock_at)
  #     for that override. The field will be present as null if no matching peer review override exists.
  #
  # @argument exclude[] [Array]
  #   Array of strings indicating what data to exclude from the response.
  #   Valid values:
  #   - "peer_review_overrides": when include[]=peer_review is also specified, the
  #     peer_review_sub_assignment object will not include the overrides array, reducing the
  #     response payload size. This is useful when using include[]=child_peer_review_override_dates
  #     since the peer review override data is already embedded in the parent assignment overrides.
  #
  # @returns LearningObjectDates
  def show
    route = polymorphic_url([:api_v1, @context, asset, :date_details])
    overrides = Api.paginate(overridable.all_assignment_overrides.active, self, route)

    includes = Array(params[:include])
    excludes = Array(params[:exclude])

    include_child_peer_review_override_dates = includes.include?("child_peer_review_override_dates")
    all_overrides = assignment_overrides_json(overrides, @current_user, include_names: true, include_child_peer_review_override_dates:)

    include_peer_review = includes.include?("peer_review")
    exclude_peer_review_overrides = excludes.include?("peer_review_overrides")

    render json: {
      **learning_object_dates_json(asset, overridable, include_peer_review:, exclude_peer_review_overrides:),
      **blueprint_date_locks_json(asset),
      overrides: all_overrides,
    }
  end

  # @API Update a learning object's date information
  #
  # Updates date-related information for learning objects, including due date, availability dates,
  # override status, and assignment overrides.
  #
  # Returns 204 No Content response code if successful.
  #
  # @argument due_at [DateTime]
  #   The learning object's due date. Not applicable for pages and files.
  #
  # @argument unlock_at [DateTime]
  #   The learning object's unlock date. Must be before the due date if there is one.
  #
  # @argument lock_at [DateTime]
  #   The learning object's lock date. Must be after the due date if there is one.
  #
  # @argument only_visible_to_overrides [Boolean]
  #   Whether the learning object is only assigned to students who are targeted by an override.
  #
  # @argument assignment_overrides[] [Array]
  #   List of overrides to apply to the learning object. Overrides that already exist should include
  #   an ID and will be updated if needed. New overrides will be created for overrides in the list
  #   without an ID. Overrides not included in the list will be deleted. Providing an empty list
  #   will delete all of the object's overrides. Keys for each override object can include: 'id',
  #   'title', 'student_ids', 'course_section_id', 'course_id', 'noop_id', and 'unassign_item'.
  #   Set assignment and quiz dates on the item itself. Visibility overrides inherit them.
  #
  # @argument peer_review [Hash]
  #   Optional peer review configuration for assignments with peer reviews enabled.
  #   Requires the peer_review_allocation_and_grading feature flag.
  #   Keys can include: 'due_at', 'unlock_at', 'lock_at', 'peer_review_overrides'
  #
  # @argument peer_review[due_at] [DateTime]
  #   The peer review due date
  #
  # @argument peer_review[unlock_at] [DateTime]
  #   The peer review unlock date (when peer reviews become available)
  #
  # @argument peer_review[lock_at] [DateTime]
  #   The peer review lock date (when peer reviews are no longer available)
  #
  # @argument peer_review[peer_review_overrides][] [Array]
  #   List of peer review overrides. Each override can include: 'id', 'due_at',
  #   'unlock_at', 'lock_at', 'student_ids', 'course_section_id', 'course_id',
  #   'group_id', 'unassign_item'
  #
  # @example_request
  #   curl https://<canvas>/api/v1/courses/:course_id/assignments/:assignment_id/date_details \
  #     -X PUT \
  #     -H 'Authorization: Bearer <token>' \
  #     -H 'Content-Type: application/json' \
  #     -d '{
  #           "due_at": "2012-07-01T23:59:00-06:00",
  #           "unlock_at": "2012-06-01T00:00:00-06:00",
  #           "lock_at": "2012-08-01T00:00:00-06:00",
  #           "only_visible_to_overrides": true,
  #           "assignment_overrides": [
  #             {
  #               "id": 212,
  #               "course_section_id": 3564
  #             },
  #             {
  #               "title": "an assignment override",
  #               "student_ids": [1, 2, 3]
  #             }
  #           ],
  #           "peer_review": {
  #             "due_at": "2012-07-05T23:59:00-06:00",
  #             "unlock_at": "2012-07-02T23:59:00-06:00",
  #             "lock_at": "2012-07-10T23:59:00-06:00",
  #             "peer_review_overrides": [
  #               {
  #                 "id": 312,
  #                 "course_section_id": 3564,
  #                 "due_at": "2012-07-06T23:59:00-06:00"
  #               }
  #             ]
  #           }
  #         }'
  def update
    if overridable.try(:is_child_content?)
      updating_due_dates = false
      updating_availability_dates = false

      updating_due_dates = true if params.key?(:due_at) || params.key?("due_at")
      updating_availability_dates = true if params.key?(:unlock_at) || params.key?("unlock_at") || params.key?(:lock_at) || params.key?("lock_at")

      if params[:assignment_overrides].present?
        params[:assignment_overrides].each do |override|
          updating_due_dates = true if override.key?(:due_at) || override.key?("due_at")
          updating_availability_dates = true if override.key?(:unlock_at) || override.key?("unlock_at") || override.key?(:lock_at) || override.key?("lock_at")
        end
      end

      if (updating_due_dates && overridable.try(:editing_restricted?, :due_dates)) ||
         (updating_availability_dates && overridable.try(:editing_restricted?, :availability_dates))
        return render_unauthorized_action
      end
    end

    case asset.class_name
    when "Assignment"
      update_assignment(asset, object_update_params)
    when "Quizzes::Quiz"
      update_quiz(asset, object_update_params)
    when "WikiPage"
      if wiki_page_needs_assignment?
        apply_assignment_parameters(object_update_params.merge(set_assignment: true), asset)
      elsif asset == overridable
        update_ungraded_object(asset, object_update_params)
      else
        update_assignment(overridable, object_update_params)
      end
    when "Attachment"
      update_ungraded_object(asset, object_update_params)
    end
  end

  def convert_tag_overrides_to_adhoc_overrides
    errors = OverrideConverterService.convert_tags_to_adhoc_overrides_for(
      learning_object: asset,
      course: @context
    )

    if errors
      return render json: { errors: }, status: :bad_request
    end

    head :no_content
  end

  private

  def check_authorized_action
    return render json: { error: "This API does not support files." }, status: :bad_request if asset.is_a?(Attachment) && !Account.site_admin.feature_enabled?(:differentiated_files)

    render_unauthorized_action unless asset.grants_right?(@current_user, :manage_assign_to)
  end

  def asset
    @asset ||= if params[:assignment_id]
                 @context.active_assignments.find(params[:assignment_id])
               elsif params[:quiz_id]
                 @context.active_quizzes.find(params[:quiz_id])
               elsif params[:context_module_id]
                 @context.context_modules.not_deleted.find(params[:context_module_id])
               elsif params[:url_or_id]
                 @context.wiki.find_page(params[:url_or_id]) || not_found
               elsif params[:attachment_id]
                 @context.attachments.not_deleted.find(params[:attachment_id])
               end
  end

  # this is the object that has the overrides and the base dates (usually the same as the asset, but not always)
  def overridable
    # pages might have an assignment if they're "allowed in mastery paths"
    @overridable ||= (asset.is_a?(WikiPage) && asset.assignment) ? asset.assignment : asset
  end

  def update_assignment(assignment, params)
    assignment.updating_user = @current_user
    result = update_api_assignment(assignment, params, @current_user)
    return head :no_content if [:created, :ok].include?(result)

    render json: assignment.errors, status: (result == :forbidden) ? :forbidden : :bad_request
  end

  def remove_differentiation_tag_overrides(overrides_to_delete)
    tag_overrides = overrides_to_delete.select { |o| o.set_type == "Group" && o.set.non_collaborative? }
    tag_overrides.each(&:destroy!)
  end

  def update_quiz(quiz, params)
    return render json: quiz.errors, status: :forbidden unless grading_periods_allow_submittable_update?(quiz, params)

    overrides = params.delete :assignment_overrides
    if overrides
      batch = prepare_assignment_overrides_for_batch_update(quiz, overrides, @current_user)
      return render json: quiz.errors, status: :forbidden unless grading_periods_allow_assignment_overrides_batch_update?(quiz, batch)
    end

    Assignment.suspend_due_date_caching do
      quiz.transaction do
        # remove differentiation tag overrides if they are being deleted
        # and account setting is disabled. The quiz will fail validation
        # if these overrides exist and the account setting is disabled
        if !@context.account.allow_assign_to_differentiation_tags? && batch.present?
          remove_differentiation_tag_overrides(batch[:overrides_to_delete])
        end

        quiz.update!(params)
        perform_batch_update_assignment_overrides(quiz, batch) if overrides
      end
    end

    if quiz.assignment
      quiz.assignment.clear_cache_key(:availability)
      SubmissionLifecycleManager.recompute(quiz.assignment, update_grades: true, executing_user: @current_user)
    end

    head :no_content
  rescue ActiveRecord::RecordInvalid => e
    render json: e.record.errors, status: :bad_request
  end

  def update_ungraded_object(object, params)
    overrides = params.delete :assignment_overrides

    batch = prepare_assignment_overrides_for_batch_update(object, overrides, @current_user) if overrides
    object.transaction do
      object.update!(params)
      perform_batch_update_assignment_overrides(object, batch) if overrides
    end
    object.clear_cache_key(:availability) if caches_availability?
    head :no_content
  end

  def allow_due_at?
    asset.is_a?(Assignment) || asset.is_a?(Quizzes::Quiz)
  end

  def caches_availability?
    asset.is_a?(Assignment) || asset.is_a?(Quizzes::Quiz) || asset.is_a?(WikiPage)
  end

  def wiki_page_needs_assignment?
    asset.is_a?(WikiPage) &&
      asset.assignment.nil? &&
      @context.conditional_release? &&
      params[:assignment_overrides]&.any? { |override| override[:noop_id].present? }
  end

  def object_update_params
    allowed_params = [:unlock_at,
                      :lock_at,
                      :only_visible_to_overrides,
                      { assignment_overrides: strong_anything }]

    allowed_params.unshift(:due_at) if allow_due_at?
    allowed_params.push({ peer_review: strong_anything }) if allow_peer_reviews?
    params.permit(*allowed_params)
  end

  def allow_peer_reviews?
    asset.is_a?(Assignment) && asset.peer_reviews? && @context.feature_enabled?(:peer_review_allocation_and_grading)
  end
end
