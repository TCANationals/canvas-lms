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

class Assignment < AbstractAssignment
  include Accessibility::Scannable

  # Later versions of Rails try to read the attribute when setting an error for that attribute. In order to maintain
  # backwards compatibility with error consumers, create a fake attribute :custom_params so it doesn't error out.
  attr_reader :custom_params
  attr_accessor :question_count, :skip_peer_review_sub_assignment_sync

  has_one :peer_review_sub_assignment, -> { active }, foreign_key: :parent_assignment_id, inverse_of: :parent_assignment, dependent: :destroy
  has_many :allocation_rules,
           dependent: :destroy,
           inverse_of: :assignment

  validates :parent_assignment_id, absence: true
  validate :unpublish_ok?, if: -> { will_save_change_to_workflow_state?(to: "unpublished") }
  validate :peer_review_count_changes_ok?, if: :peer_review_count_changed?
  validate :peer_reviews_changes_ok?, if: :will_save_change_to_peer_reviews?

  before_save :before_soft_delete, if: -> { will_save_change_to_workflow_state?(to: "deleted") }

  after_update :delete_allocation_rules, if: :peer_reviews_changed?
  after_save :sync_peer_review_sub_assignment, if: :should_sync_peer_review_sub_assignment?
  after_save :sync_stream_items_hidden, if: :saved_change_to_suppress_assignment?

  set_broadcast_policy do |p|
    p.dispatch :assignment_due_date_changed
    p.to do |assignment|
      # everyone who is _not_ covered by an assignment override affecting due_at
      # (the AssignmentOverride records will take care of notifying those users)
      excluded_ids = participants_with_overridden_due_at.to_set(&:id)
      BroadcastPolicies::AssignmentParticipants.new(assignment, excluded_ids).to
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_assignment_due_date_changed?
    end
    p.data { course_broadcast_data }

    p.dispatch :assignment_changed
    p.to do |assignment|
      BroadcastPolicies::AssignmentParticipants.new(assignment).to
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_assignment_changed?
    end
    p.data { course_broadcast_data }

    p.dispatch :assignment_created
    p.to do |assignment|
      BroadcastPolicies::AssignmentParticipants.new(assignment).to
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_assignment_created?
    end
    p.data { course_broadcast_data }
    p.filter_asset_by_recipient do |assignment, user|
      assignment.overridden_for(user, skip_clone: true)
    end

    p.dispatch :submissions_posted
    p.to do |assignment|
      assignment.course.participating_instructors_by_date
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_submissions_posted?
    end
    p.data do |record|
      if record.posting_params_for_notifications.present?
        record.posting_params_for_notifications.merge(course_broadcast_data)
      else
        course_broadcast_data
      end
    end
  end

  def effective_group_category_id
    group_category_id
  end

  # Preloads the peer_review_submissions flag for a collection of assignments.
  # This is more efficient than calling peer_review_submissions? on each assignment individually.
  def self.preload_peer_review_submissions(assignments)
    return unless assignments.any?

    peer_review_submission_assignment_ids = assignment_ids_with_peer_review_submissions(assignments.map(&:id))
    assignments.each { |a| a.peer_review_submissions = peer_review_submission_assignment_ids.include?(a.id) }
  end

  # Returns the IDs of assignments that have completed peer review submissions.
  def self.assignment_ids_with_peer_review_submissions(assignment_ids)
    AssessmentRequest
      .from(sanitize_sql(["unnest('{?}'::int8[]) as peer_review_assignments (assignment_id)", assignment_ids]))
      .where(
        AssessmentRequest
          .where(workflow_state: "completed")
          .joins(:submission)
          .where("submissions.assignment_id = peer_review_assignments.assignment_id")
          .arel.exists
      )
      .distinct.pluck("peer_review_assignments.assignment_id")
  end

  def peer_review_overrides_for_dates
    return nil unless context.feature_enabled?(:peer_review_allocation_and_grading)
    return nil unless peer_reviews?

    peer_review_sub = peer_review_sub_assignment
    return nil unless peer_review_sub

    {
      overrides: peer_review_sub.assignment_overrides.active.index_by(&:parent_override_id),
      peer_review_sub:
    }
  end

  # Duplicates the course module content tags for the assignment to the new assignment.
  # @param new_assignment [Assignment] the assignment to duplicate the content tags for
  #
  # @return [void]
  def restore_module_content_tags_to(new_assignment:)
    return if new_assignment.nil? || new_assignment.duplicate_of_id != duplicate_of_id || context_type != "Course"

    # The original assignment is the one that the current assignment was copied from.
    original_assignment = Assignment.unscoped.find_by(id: duplicate_of_id)
    return if original_assignment.nil?

    # The current assignment is the one that was copied, but got into a "failed" state.
    # It has the context module tags that we want to restore
    current_context_module_tags = ContentTag.where(
      content_id: id,
      content_type: "Assignment",
      context_id:,
      context_type:,
      tag_type: "context_module"
    )

    # We need to duplicate the tags
    # from the current assignment for the new assignment.
    current_context_module_tags.each do |current_context_module_tag|
      current_context_module_tag.content_id = new_assignment.id
      current_context_module_tag.workflow_state = original_assignment.published? ? "active" : "unpublished"
      current_context_module_tag.save!
    end
  end

  # Returns true if there are completed peer review submissions for this assignment.
  # Overrides the AbstractAssignment stub implementation.
  def peer_review_submissions?
    return @peer_review_submissions unless @peer_review_submissions.nil?

    AssessmentRequest.completed_for_assignment(id).exists?
  end

  def restore(from = nil)
    transaction do
      super

      next unless context.feature_enabled?(:peer_review_allocation_and_grading)

      deleted_peer_review_sub = PeerReviewSubAssignment
                                .unscoped
                                .where(parent_assignment_id: id, workflow_state: "deleted")
                                .order(id: :desc)
                                .first
      next unless deleted_peer_review_sub

      deleted_peer_review_sub.restore
      association(:peer_review_sub_assignment).reset
      PeerReview::PeerReviewUpdaterService.call(parent_assignment: self)
    end
  end

  private

  def before_soft_delete
    peer_review_sub_assignment&.destroy
  end

  # These methods follow the Rails validation helper convention: they add errors
  # and use early returns as guards, not to return a boolean predicate value.
  # rubocop:disable Style/ReturnNilInPredicateMethodDefinition
  def peer_review_count_changes_ok?
    return unless peer_reviews?
    return unless peer_review_sub_assignment.present?

    if peer_review_submissions?
      errors.add :peer_review_count,
                 I18n.t("Students have already submitted peer reviews, so reviews required and points cannot be changed.")
    end
  end

  def peer_reviews_changes_ok?
    return unless peer_reviews_change_to_be_saved == [true, false]
    return unless peer_review_sub_assignment.present?

    if context.feature_enabled?(:peer_review_allocation_and_grading)
      return unless peer_review_submissions?

      errors.add :peer_reviews,
                 I18n.t("cannot be disabled for assignments with graded peer reviews when students have already submitted reviews")
    else
      # For backward compatibility, prevent disabling peer reviews for assignments with graded peer reviews in legacy mode
      errors.add :peer_reviews,
                 I18n.t("cannot be disabled for assignments with graded peer reviews in legacy mode")
    end
  end
  # rubocop:enable Style/ReturnNilInPredicateMethodDefinition

  def governs_submittable?
    true
  end

  def should_sync_peer_review_sub_assignment?
    return false if skip_peer_review_sub_assignment_sync
    return false unless context.feature_enabled?(:peer_review_allocation_and_grading)
    return false unless peer_review_sub_assignment.present?

    previous_changes.keys.intersect?(PeerReviewSubAssignment::SYNCABLE_ATTRIBUTES)
  end

  def sync_peer_review_sub_assignment
    PeerReview::PeerReviewUpdaterService.call(parent_assignment: self)
  end

  def sync_stream_items_hidden
    submission_ids = submissions.active.pluck(:id)
    stream_items = StreamItem.select(%i[id context_type context_id])
                             .where(asset_type: "Submission", asset_id: submission_ids)
                             .preload(:context).to_a
    stream_item_contexts = stream_items.map { |si| [si.context_type, si.context_id] }
    user_ids = submissions.map(&:user_id).uniq

    Shard.partition_by_shard(user_ids) do |user_ids_subset|
      StreamItemInstance.where(stream_item_id: stream_items, user_id: user_ids_subset)
                        .update_all_with_invalidation(stream_item_contexts, hidden: suppress_assignment?)
    end
  end

  def unpublish_ok?
    if has_student_submissions?
      errors.add :workflow_state, I18n.t("Can't unpublish if there are student submissions for the assignment")
    end
  end

  def peer_reviews_changed?
    saved_change_to_peer_reviews?(from: true, to: false)
  end

  def delete_allocation_rules
    allocation_rules.update_all(workflow_state: "deleted")
  end

  def a11y_scannable_attributes
    # We need to run the scan on title and workflow_state change as well otherwise AccessibilityResourceScan will be out of date
    # TODO: RCX-4463 remove title and workflow_state
    %i[title description workflow_state]
  end

  def excluded_from_accessibility_scan?
    # Check submission_types directly for online_quiz to catch assignments
    # created by quizzes before the quiz association is set
    submission_types == "online_quiz" || external_tool?
  end
end
