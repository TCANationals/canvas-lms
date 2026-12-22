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

import {getUrlWithHorizonParams} from '@canvas/horizon/utils'
import fakeENV from '@canvas/test-utils/fakeENV'
import Assignment from '../Assignment'

// Mock the horizon utils module
vi.mock('@canvas/horizon/utils', () => ({
  getUrlWithHorizonParams: vi.fn(),
}))

describe('Assignment URL Methods', () => {
  let originalLocation

  beforeEach(() => {
    fakeENV.setup()
    originalLocation = window.location
    delete window.location
    window.location = {href: '', origin: 'https://canvas.instructure.com'}
    // Clear all mocks before each test
    vi.clearAllMocks()
  })

  afterEach(() => {
    fakeENV.teardown()
    window.location = originalLocation
  })

  describe('htmlUrl', () => {
    test('calls getUrlWithHorizonParams for regular assignment', () => {
      getUrlWithHorizonParams.mockReturnValue('https://example.com/assignments/1?content_only=true')

      const assignment = new Assignment({html_url: 'https://example.com/assignments/1'})
      const result = assignment.htmlUrl()

      expect(getUrlWithHorizonParams).toHaveBeenCalledWith('https://example.com/assignments/1')
      expect(result).toBe('https://example.com/assignments/1?content_only=true')
    })

  })

  describe('htmlEditUrl', () => {
    test('calls getUrlWithHorizonParams with edit path', () => {
      getUrlWithHorizonParams.mockReturnValue(
        'https://example.com/assignments/1/edit?content_only=true',
      )

      const assignment = new Assignment({html_url: 'https://example.com/assignments/1'})
      const result = assignment.htmlEditUrl()

      expect(getUrlWithHorizonParams).toHaveBeenCalledWith('https://example.com/assignments/1/edit')
      expect(result).toBe('https://example.com/assignments/1/edit?content_only=true')
    })
  })

  describe('horizon parameter integration', () => {
    test('all URL methods work correctly when horizon course is enabled', () => {
      // Setup horizon course environment
      window.ENV.horizon_course = true
      getUrlWithHorizonParams.mockImplementation((url, additionalParams) => {
        const urlObj = new URL(url, 'https://canvas.instructure.com')
        urlObj.searchParams.set('content_only', 'true')
        urlObj.searchParams.set('instui_theme', 'career')
        urlObj.searchParams.set('force_classic', 'true')

        if (additionalParams) {
          Object.entries(additionalParams).forEach(([key, value]) => {
            urlObj.searchParams.set(key, value)
          })
        }

        return urlObj.toString()
      })

      const assignment = new Assignment({html_url: 'https://example.com/assignments/1'})

      const htmlUrl = assignment.htmlUrl()
      const editUrl = assignment.htmlEditUrl()

      expect(htmlUrl).toContain('content_only=true')
      expect(htmlUrl).toContain('instui_theme=career')
      expect(htmlUrl).toContain('force_classic=true')

      expect(editUrl).toContain('content_only=true')
    })

    test('all URL methods work correctly when horizon course is disabled', () => {
      // Setup non-horizon course environment
      window.ENV.horizon_course = false
      // Mock implementation should append additionalParams even when not in horizon course
      getUrlWithHorizonParams.mockImplementation((url, additionalParams = {}) => {
        if (Object.keys(additionalParams).length === 0) {
          return url
        }
        const urlObj = new URL(url, 'https://canvas.instructure.com')
        Object.entries(additionalParams).forEach(([key, value]) => {
          urlObj.searchParams.set(key, value)
        })
        return urlObj.toString()
      })

      const assignment = new Assignment({html_url: 'https://example.com/assignments/1'})

      const htmlUrl = assignment.htmlUrl()
      const editUrl = assignment.htmlEditUrl()

      expect(htmlUrl).toBe('https://example.com/assignments/1')
      expect(editUrl).toBe('https://example.com/assignments/1/edit')

      expect(htmlUrl).not.toContain('content_only')
      expect(editUrl).not.toContain('content_only')
    })

  })
})
