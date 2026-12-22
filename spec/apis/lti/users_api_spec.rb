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
#

require_relative "lti2_api_spec_helper"
require_relative "../api_spec_helper"

module Lti
  describe UsersApiController, type: :request do
    include_context "lti2_api_spec_helper"

    let(:authorized_services) do
      [
        { "service" => "vnd.Canvas.GroupIndex", "action" => ["GET"], "@type" => "RestServiceProfile" }
      ]
    end

    before do
      tool_proxy.raw_data["security_contract"]["tool_service"] = authorized_services
      tool_proxy.save!
    end

    describe "#group_index" do
      include Api::V1::User

      let(:service_name) { UsersApiController::USER_SERVICE }
      let(:course) { course_model }
      let(:group) { group_model(context: course) }
      let(:group_index_endpoint) { "/api/lti/groups/#{group.global_id}/users" }
      let(:student_lti_id) { SecureRandom.uuid }

      let(:student_one) do
        student_in_course(course: group.context)
        @student.update!(lti_context_id: student_lti_id)
        @student
      end

      let(:student_two) do
        student_in_course(course: group.context)
        @student
      end

      let(:student_three) do
        student_in_course(course: group.context)
        @student.update!(email: "student@test.com")
        @student
      end

      before do
        group.context.update!(account: tool_proxy.account)
        group.add_user(student_one, "accepted")
        group.add_user(student_two, "accepted")
        group.add_user(student_three, "accepted")
      end

      it "returns a list of users in the specified group" do
        get group_index_endpoint, headers: request_headers
        parsed_body = JSON.parse(response.body)
        expected_json = group.users.map do |user|
          user_json(user, user, nil, [], group.context, tool_includes: %w[email lti_id]).as_json
        end
        expect(parsed_body).to match_array(expected_json)
      end

      it "responds with 401 if group is not in tool context" do
        group.context.update!(account: account_model)
        get group_index_endpoint, headers: request_headers
        expect(response).to be_unauthorized
      end

      it "responds with 401 if the group is not active" do
        group.update!(workflow_state: "deleted")
        get group_index_endpoint, headers: request_headers
        expect(response).to be_unauthorized
      end

      it "responds with 404 if group is not found" do
        get "/api/lti/groups/#{group.global_id + 1}/users", headers: request_headers
        expect(response).to be_not_found
      end

      it "includes user lti id" do
        get group_index_endpoint, headers: request_headers
        parsed_body = JSON.parse(response.body)
        user_json = parsed_body.find { |u| u["id"] == student_one.id }
        expect(user_json["lti_id"]).to eq student_one.lti_context_id
      end

      it "does not include students who are not in the group" do
        student_in_course(course: group.context)
        get group_index_endpoint, headers: request_headers
        parsed_body = JSON.parse(response.body)
        expected_json = group.users.map do |user|
          user_json(user, user, nil, [], group.context, tool_includes: %w[email lti_id]).as_json
        end
        expect(parsed_body).to match_array(expected_json)
      end
    end
  end
end
