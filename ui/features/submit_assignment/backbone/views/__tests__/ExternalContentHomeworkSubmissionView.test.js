/*
 * Copyright (C) 2018 - present Instructure, Inc.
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

import Backbone from '@canvas/backbone'
import ExternalContentHomeworkSubmissionView from '../ExternalContentHomeworkSubmissionView'

function newView() {
  const view = new ExternalContentHomeworkSubmissionView()
  view.externalTool = {}
  view.model = new Backbone.Model({})
  return view
}

describe('ExternalContentHomeworkSubmissionView#_triggerSubmit', () => {
  test('submits the assignment', () => {
    const view = newView()
    const submitSpy = vi.fn()

    view.submitHomework = submitSpy
    view._triggerSubmit({preventDefault: () => {}, stopPropagation: () => {}})

    expect(submitSpy).toHaveBeenCalled()
  })
})
