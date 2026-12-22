/*
 * Copyright (C) 2025 - present Instructure, Inc.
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
import {render} from '@testing-library/react'
import {QueryClient, QueryClientProvider} from '@tanstack/react-query'
import {setupServer} from 'msw/node'
import {graphql, http, HttpResponse} from 'msw'
import WidgetDashboardContainer from '../WidgetDashboardContainer'
import {WidgetDashboardProvider} from '../hooks/useWidgetDashboardContext'
import {WidgetDashboardEditProvider} from '../hooks/useWidgetDashboardEdit'
import {WidgetLayoutProvider} from '../hooks/useWidgetLayout'
import {ResponsiveProvider} from '../hooks/useResponsiveContext'
import {defaultGraphQLHandlers, clearWidgetDashboardCache, PlatformTestWrapper} from './testHelpers'
import fakeENV from '@canvas/test-utils/fakeENV'

const mockStatisticsData = {
  data: {
    legacyNode: {
      _id: '123',
      enrollments: [
        {
          course: {
            _id: '1',
            name: 'Introduction to Computer Science',
            submissionStatistics: {
              submissionsDueCount: 3,
              missingSubmissionsCount: 1,
              submissionsSubmittedCount: 5,
            },
          },
        },
      ],
    },
  },
}

let queryClient: QueryClient

const server = setupServer(
  ...defaultGraphQLHandlers,
  graphql.query('GetUserCourseStatistics', () => {
    return HttpResponse.json(mockStatisticsData)
  }),
  graphql.query('GetUserCourseWork', () => {
    return HttpResponse.json({
      data: {
        legacyNode: {
          _id: '123',
          enrollments: [
            {
              course: {
                _id: '123',
                name: 'Test Course',
                assignmentsConnection: {
                  nodes: [],
                },
              },
            },
          ],
        },
      },
    })
  }),
  http.get('/api/v1/dashboard/dashboard_cards', () => {
    return HttpResponse.json([])
  }),
  http.get('/api/v1/planner/items', () => {
    return HttpResponse.json([])
  }),
)

const setup = (contextProps = {}) => {
  queryClient = new QueryClient({
    defaultOptions: {
      queries: {
        retry: false,
        gcTime: 0,
      },
    },
  })

  const renderResult = render(
    <PlatformTestWrapper>
      <QueryClientProvider client={queryClient}>
        <WidgetDashboardProvider {...contextProps}>
          <WidgetDashboardEditProvider>
            <WidgetLayoutProvider>
              <ResponsiveProvider matches={['desktop']}>
                <WidgetDashboardContainer />
              </ResponsiveProvider>
            </WidgetLayoutProvider>
          </WidgetDashboardEditProvider>
        </WidgetDashboardProvider>
      </QueryClientProvider>
    </PlatformTestWrapper>,
  )

  return {
    ...renderResult,
    cleanup: () => {
      queryClient.clear()
    },
  }
}

describe('WidgetDashboardContainer - Dashboard Toggle Button', () => {
  beforeAll(() => {
    server.listen({onUnhandledRequest: 'error'})
  })

  beforeEach(() => {
    fakeENV.setup({
      current_user_id: '123',
    })
    clearWidgetDashboardCache()
    Object.defineProperty(window, 'location', {
      value: {reload: vi.fn()},
      writable: true,
    })
  })

  afterEach(() => {
    server.resetHandlers()
    if (queryClient) {
      queryClient.clear()
    }
    fakeENV.teardown()
  })

  afterAll(() => {
    server.close()
  })

  it('should render switch to old dashboard button when widget_dashboard_overridable is set', () => {
    fakeENV.setup({
      current_user_id: '123',
      widget_dashboard_overridable: true,
    })

    const {getByTestId, cleanup} = setup()

    expect(getByTestId('switch-to-old-dashboard-button')).toBeInTheDocument()
    expect(getByTestId('switch-to-old-dashboard-button')).toHaveTextContent(
      'Switch to old dashboard view',
    )

    cleanup()
  })

  it('should not render switch button when widget_dashboard_overridable is undefined', () => {
    const {queryByTestId, cleanup} = setup()

    expect(queryByTestId('switch-to-old-dashboard-button')).not.toBeInTheDocument()

    cleanup()
  })

  it('should not render switch button when widget_dashboard_overridable is false', () => {
    fakeENV.setup({
      current_user_id: '123',
      widget_dashboard_overridable: false,
    })

    const {queryByTestId, cleanup} = setup()

    expect(queryByTestId('switch-to-old-dashboard-button')).not.toBeInTheDocument()

    cleanup()
  })

  it('should render clickable switch button', async () => {
    fakeENV.setup({
      current_user_id: '123',
      widget_dashboard_overridable: true,
    })

    const {getByTestId, cleanup} = setup()

    const switchButton = getByTestId('switch-to-old-dashboard-button')
    expect(switchButton).toBeEnabled()

    cleanup()
  })
})
