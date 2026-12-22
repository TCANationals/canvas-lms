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

class UserService < ApplicationRecord
  include Workflow

  belongs_to :user
  attr_reader :password

  validates :user_id, :service, :service_user_id, :workflow_state, presence: true
  validates :service_user_id, :service_user_name, length: { maximum: maximum_string_length }

  before_save :infer_defaults
  after_save :assert_relations
  after_save :touch_user
  after_save :clear_cache_key

  def assert_relations
    if user_id && service
      UserService.where(user_id:, service:).where("id<>?", self).delete_all
    end
    true
  end

  def clear_cache_key
    user.clear_cache_key(:user_services)
  end

  def infer_defaults
    self.refresh_at ||= Time.now.utc
  end
  protected :infer_defaults

  workflow do
    state :active do
      event :failed_request, transitions_to: :failed
    end

    state :failed
  end

  scope :of_type, ->(type) { where(type: type.to_s) }

  scope :to_be_polled, -> { where("refresh_at<", Time.now.utc).order(:refresh_at).limit(1) }
  scope :for_user, ->(user) { where(user_id: user) }
  scope :for_service, lambda { |service|
    service = service.service if service.is_a?(UserService)
    where(service: service.to_s)
  }
  scope :visible, -> { where("visible") }

  def service_name
    service.titleize
  end

  def password=(password)
    self.crypted_password, self.password_salt = Canvas::Security.encrypt_password(password, "instructure_user_service")
  end

  def decrypted_password
    return nil unless password_salt && crypted_password

    Canvas::Security.decrypt_password(crypted_password, password_salt, "instructure_user_service")
  end

  def self.register_from_params(user, params = {})
    raise "Unknown Service Type" unless params[:service] == "diigo"

    service = user.user_services.where(service: "diigo", protocol: "http-auth").first_or_initialize
    service.service_domain = "diigo.com"
    service.service_user_id = service.service_user_name = params[:user_name]
    service.password = params[:password] if params[:password]
    service.type = service_type(service.service)
    service.save!
    service
  end

  def has_profile_link?
    true
  end

  def self.sort_position(type)
    case type
    when "diigo"
      8
    else
      999
    end
  end

  def self.short_description(type)
    case type
    when "diigo"
      t "#user_service.descriptions.diigo", "Diigo is a collaborative link-sharing tool.  You can tag any page on the Internet for later reference.  You can also link to other users' Diigo accounts to share links of similar interest."
    else # 'google_calendar'
      ""
    end
  end

  def self.registration_url(type)
    case type
    when "google_calendar"
      "http://calendar.google.com"
    when "diigo"
      "https://www.diigo.com/sign-up"
    else
      nil
    end
  end

  def service_user_link
    case service
    when "google_calendar"
      "http://calendar.google.com"
    when "diigo"
      "http://www.diigo.com/user/#{service_user_name}"
    else
      "http://www.instructure.com"
    end
  end

  def self.service_type(type)
    case type
    when "diigo"
      "BookmarkService"
    else
      "UserService"
    end
  end

  def self.serialization_excludes
    %i[crypted_password password_salt]
  end

  def self.associated_shards(_service, _service_user_id)
    [Shard.default]
  end
end
