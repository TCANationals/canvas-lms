/*
 * Copyright (C) 2024 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import React from 'react'
import {render, act, fireEvent} from '@testing-library/react'
import {DashboardHeader} from '../DashboardHeader'
import injectGlobalAlertContainers from '@canvas/util/react/testing/injectGlobalAlertContainers'
import {resetPlanner} from '@canvas/planner'

vi.mock('@canvas/planner', async () => {
  const actual = await vi.importActual('@canvas/planner')
  return {
    ...actual,
    resetPlanner: vi.fn(),
    initializePlanner: vi.fn().mockResolvedValue(),
    loadPlannerDashboard: vi.fn(),
  }
})

injectGlobalAlertContainers()

vi.useFakeTimers()

const defaultEnv = {
  current_user: {id: '1'},
  current_user_roles: ['user', 'student'],
  MOMENT_LOCALE: 'en',
  TIMEZONE: 'UTC',
}

const defaultProps = {
  dashboard_view: 'planner',
  planner_enabled: true,
  allowElementaryDashboard: false,
  env: defaultEnv,
}

const FakeDashboardHeader = props => (
  <>
    <DashboardHeader id="dashboard_header_container" {...props} />
    <div id="flashalert_message_holder" style={{display: 'block'}} />
    <div id="dashboard-planner" style={{display: 'block'}} />
    <div id="dashboard-activity" style={{display: 'block'}} />
    <div id="DashboardCard_Container" style={{display: 'block'}} />
    <div id="application" />
  </>
)

describe('DashboardHeader', () => {
  let plannerSpy
  let saveDashboardViewSpy
  let cardLoadSpy

  beforeEach(() => {
    window.ENV = {
      ...defaultEnv,
      MOMENT_LOCALE: 'en',
      TIMEZONE: 'UTC',
      PREFERENCES: {},
      STUDENT_PLANNER_COURSES: [],
    }
    resetPlanner()
    plannerSpy = vi.spyOn(DashboardHeader.prototype, 'loadPlannerComponent')
    saveDashboardViewSpy = vi
      .spyOn(DashboardHeader.prototype, 'saveDashboardView')
      .mockImplementation(() => {})
    cardLoadSpy = vi.spyOn(DashboardHeader.prototype, 'loadCardDashboard')
    document.body.innerHTML = ''
    document.body.innerHTML = `
      <div id="dashboard-planner" style="display: none;"></div>
      <div id="dashboard-planner-header" style="display: none;"></div>
      <div id="dashboard-planner-header-aux" style="display: none;"></div>
      <div id="dashboard-activity" style="display: block;"></div>
      <div id="DashboardCard_Container" style="display: none;"></div>
      <div id="right-side-wrapper" style="display: none;"></div>
    `
  })

  afterEach(() => {
    plannerSpy.mockRestore()
    saveDashboardViewSpy.mockRestore()
    cardLoadSpy.mockRestore()
    resetPlanner()
    document.body.innerHTML = ''
  })

  it('renders', () => {
    const {container} = render(
      <DashboardHeader planner_enabled={true} planner_selected={true} env={window.ENV} />,
    )
    expect(container).toBeTruthy()
  })

  it('switches between dashboard views', async () => {
    const {getByRole} = render(
      <FakeDashboardHeader planner_enabled={false} dashboard_view="activity" />,
    )

    const dashboardActivity = document.getElementById('dashboard-activity')
    const dashboardCards = document.getElementById('DashboardCard_Container')

    // Initial state should show activity view
    expect(dashboardActivity.style.display).toBe('block')
    expect(dashboardCards.style.display).toBe('none')

    // Open menu and switch to cards view
    const menuButton = getByRole('button', {name: /dashboard options/i})
    await act(async () => {
      fireEvent.click(menuButton)
    })

    const cardsButton = getByRole('menuitemradio', {name: /card view/i})
    await act(async () => {
      fireEvent.click(cardsButton)
    })

    // Should now show cards view
    expect(dashboardActivity.style.display).toBe('none')
    expect(dashboardCards.style.display).toBe('block')

    // Switch back to activity view
    await act(async () => {
      fireEvent.click(menuButton)
    })

    const activityButton = getByRole('menuitemradio', {name: /recent activity/i})
    await act(async () => {
      fireEvent.click(activityButton)
    })

    // Should show activity view again
    expect(dashboardActivity.style.display).toBe('block')
    expect(dashboardCards.style.display).toBe('none')
  })

  it('shows planner view when enabled', async () => {
    const {getByRole} = render(
      <FakeDashboardHeader planner_enabled={true} dashboard_view="activity" />,
    )

    const dashboardPlanner = document.getElementById('dashboard-planner')
    const dashboardPlannerHeader = document.getElementById('dashboard-planner-header')
    const dashboardActivity = document.getElementById('dashboard-activity')
    const dashboardCards = document.getElementById('DashboardCard_Container')

    // Initial state
    expect(dashboardPlanner.style.display).toBe('none')
    expect(dashboardPlannerHeader.style.display).toBe('none')
    expect(dashboardActivity.style.display).toBe('block')

    // Switch to planner view
    const menuButton = getByRole('button', {name: /dashboard options/i})
    await act(async () => {
      fireEvent.click(menuButton)
    })

    const plannerButton = getByRole('menuitemradio', {name: /list view/i})
    await act(async () => {
      fireEvent.click(plannerButton)
    })

    // Should show planner view
    expect(dashboardPlanner.style.display).toBe('block')
    expect(dashboardPlannerHeader.style.display).toBe('block')
    expect(dashboardActivity.style.display).toBe('none')
    expect(dashboardCards.style.display).toBe('none')
  })
})
