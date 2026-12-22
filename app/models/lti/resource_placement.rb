# frozen_string_literal: true

#
# Copyright (C) 2011 - present Instructure, Inc.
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
require "lti_advantage"

# This was/is an ActiveRecord model used in LTI 2, but now mostly serves as a
# place for constants describing LTI 1.1/1.3 placements and LTI 1.3 message
# types (it would be nice to split this class..)
module Lti
  class InvalidMessageTypeForPlacementError < StandardError; end

  class ResourcePlacement < ApplicationRecord
    # *** Placements and messages constants & helpers: ***

    CANVAS_PLACEMENT_EXTENSION_PREFIX = "https://canvas.instructure.com/lti/"

    # TODO: these are strings, later constants use symbols... should probably be consistent to avoid bugs
    ACCOUNT_NAVIGATION = "account_navigation"
    ASSIGNMENT_EDIT = "assignment_edit"
    ASSIGNMENT_SELECTION = "assignment_selection"
    ASSIGNMENT_VIEW = "assignment_view"
    COURSE_NAVIGATION = "course_navigation"
    LINK_SELECTION = "link_selection"
    RESOURCE_SELECTION = "resource_selection"
    GLOBAL_NAVIGATION = "global_navigation"

    # These placements are defined in the Dynamic Registration spec
    # https://www.imsglobal.org/spec/lti-dr/v1p0
    CONTENT_AREA = "ContentArea"
    RICH_TEXT_EDITOR = "RichTextEditor"

    # Default placements for LTI 1 and LTI 2, ignored for LTI 1.3
    LEGACY_DEFAULT_PLACEMENTS = [ASSIGNMENT_SELECTION, LINK_SELECTION].freeze

    PLACEMENTS_BY_MESSAGE_TYPE = {
      LtiAdvantage::Messages::ResourceLinkRequest::MESSAGE_TYPE => %i[
        account_navigation
        assignment_edit
        assignment_group_menu
        assignment_index_menu
        assignment_menu
        assignment_selection
        assignment_view
        course_assignments_menu
        course_home_sub_navigation
        course_navigation
        course_settings_sub_navigation
        file_index_menu
        file_menu
        global_navigation
        homework_submission
        link_selection
        module_group_menu
        module_index_menu
        module_index_menu_modal
        module_menu_modal
        module_menu
        quiz_index_menu
        quiz_menu
        resource_selection
        student_context_card
        submission_type_selection
        tool_configuration
        top_navigation
        user_navigation
        wiki_index_menu
        wiki_page_menu
      ],
      LtiAdvantage::Messages::DeepLinkingRequest::MESSAGE_TYPE => %i[
        assignment_selection
        course_assignments_menu
        editor_button
        homework_submission
        link_selection
        module_index_menu_modal
        module_menu_modal
        resource_selection
        submission_type_selection
      ]
    }.freeze

    PLACEMENTS = PLACEMENTS_BY_MESSAGE_TYPE.values.flatten.uniq.freeze

    PLACEMENT_BASED_MESSAGE_TYPES = PLACEMENTS_BY_MESSAGE_TYPE.keys.freeze

    def self.add_extension_prefix_if_necessary(placement)
      "#{CANVAS_PLACEMENT_EXTENSION_PREFIX}#{placement}"
    end

    def self.valid_placements(root_account)
      PLACEMENTS.dup.tap do |p|
        p.delete(:top_navigation) unless root_account&.feature_enabled?(:top_navigation_placement)
      end
    end

    def self.update_tabs_and_return_item_banks_tab(tabs, new_label = nil)
      item_banks_tab = tabs.find { |t| t[:label] == "Item Banks" }
      if item_banks_tab
        item_banks_tab[:label] = new_label || t("#tabs.item_banks", "Item Banks")
      end
      item_banks_tab
    end

    def self.supported_message_type?(placement, message_type)
      return true if message_type.blank?
      return false if placement.blank? || PLACEMENTS.exclude?(placement.to_sym)

      PLACEMENTS_BY_MESSAGE_TYPE[message_type.to_s]&.include?(placement.to_sym)
    end

    # *** LTI 2 model stuff: ***

    PLACEMENT_LOOKUP = {
      "Canvas.placements.accountNavigation" => ACCOUNT_NAVIGATION,
      "Canvas.placements.assignmentEdit" => ASSIGNMENT_EDIT,
      "Canvas.placements.assignmentSelection" => ASSIGNMENT_SELECTION,
      "Canvas.placements.assignmentView" => ASSIGNMENT_VIEW,
      "Canvas.placements.courseNavigation" => COURSE_NAVIGATION,
      "Canvas.placements.linkSelection" => LINK_SELECTION,
    }.freeze

    belongs_to :message_handler, class_name: "Lti::MessageHandler"
    belongs_to :resource_handler, class_name: "Lti::ResourceHandler"
    validates :message_handler, :placement, presence: true

    validates :placement, inclusion: { in: PLACEMENT_LOOKUP.values }
  end
end
