# frozen_string_literal: true

#
# Copyright (C) 2026 - present Instructure, Inc.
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

require_relative "../../../common"

module EducatorDashboardPage
  #------------------------------ Selectors -----------------------------

  def widget_container_selector(widget_id)
    "[data-testid='widget-container-#{widget_id}-widget']"
  end

  #------------------------------ Elements ------------------------------

  def widget_container(widget_id)
    f(widget_container_selector(widget_id))
  end

  #------------------------------ Actions -------------------------------

  def go_to_dashboard
    get "/"
    wait_for_ajaximations
  end

end
