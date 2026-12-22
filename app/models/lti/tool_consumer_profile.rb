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

module Lti
  class ToolConsumerProfile < ApplicationRecord
    belongs_to :developer_key

    before_validation { self.uuid ||= SecureRandom.uuid }
    after_update :clear_cache

    serialize :services
    serialize :capabilities

    DEFAULT_TCP_UUID = "339b6700-e4cb-47c5-a54f-3ee0064921a9"

    DEFAULT_CAPABILITIES = %w[
      basic-lti-launch-request
      ToolProxyRegistrationRequest
      Canvas.placements.accountNavigation
      Canvas.placements.courseNavigation
      Canvas.placements.assignmentEdit
      Canvas.placements.assignmentSelection
      Canvas.placements.assignmentView
      Canvas.placements.linkSelection
      Security.splitSecret
      Context.sourcedId
    ].concat(
      Lti::VariableExpander.expansion_keys
    ).freeze

    RESTRICTED_CAPABILITIES = [
      "Canvas.placements.similarityDetection",
      "#{Lti::OriginalityReportsApiController::ORIGINALITY_REPORT_SERVICE}.url"
    ].freeze

    DEFAULT_SERVICES = [
      *Lti::IMS::ToolProxyController::SERVICE_DEFINITIONS,
      *Lti::IMS::AuthorizationController::SERVICE_DEFINITIONS,
      *Lti::IMS::ToolSettingController::SERVICE_DEFINITIONS
    ].freeze

    RESTRICTED_SERVICES = [
      *Lti::OriginalityReportsApiController::SERVICE_DEFINITIONS,
      *Lti::SubmissionsApiController::SERVICE_DEFINITIONS,
      *Lti::UsersApiController::SERVICE_DEFINITIONS,
      *Lti::PlagiarismAssignmentsApiController::SERVICE_DEFINITIONS
    ].freeze

    class << self
      def cached_find_by_developer_key(dev_key_id)
        MultiCache.fetch(cache_key(dev_key_id)) do
          GuardRail.activate(:secondary) do
            dev_key = DeveloperKey.find_cached(dev_key_id)
            dev_key.present? && dev_key.tool_consumer_profile
          end
        end
      end

      def cache_key(dev_key_id)
        global_dev_key_id = Shard.global_id_for(dev_key_id)
        "tool_consumer_profile/dev_key/#{global_dev_key_id}"
      end
    end

    private

    def clear_cache
      MultiCache.delete(self.class.cache_key(developer_key_id))
    end
  end
end
