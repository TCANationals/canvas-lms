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

import {
  IconAddLine,
  IconEditLine,
  IconGradebookLine,
  IconMutedLine,
  IconQuestionLine,
  IconStandardsLine,
  IconTrashLine,
  IconUnmutedLine,
} from '@instructure/ui-icons'

import * as AuditTrailHelpers from '../AuditTrailHelpers'
import {buildEvent} from './AuditTrailSpecHelpers'

describe('AuditTrailHelpers', () => {
  // @ts-expect-error
  function buildEventOfType(eventType, data = {}, payload = {}) {
    return buildEvent({eventType, ...data}, payload)
  }

  describe('.iconFor()', () => {
    it('returns IconAdd for "assignment_created" events', () => {
      const event = buildEventOfType('assignment_created')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconAddLine)
    })

    it('returns IconMuted for "assignment_muted" events', () => {
      const event = buildEventOfType('assignment_muted')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconMutedLine)
    })

    it('returns IconUnmuted for "assignment_unmuted" events', () => {
      const event = buildEventOfType('assignment_unmuted')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconUnmutedLine)
    })

    it('returns IconEdit for "assignment_updated" events', () => {
      const event = buildEventOfType('assignment_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconEdit for "grader_count_updated" events', () => {
      const event = buildEventOfType('grader_count_updated', {}, {grader_count: 2})
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconStandards for "grader_to_final_grader_anonymity_updated" events', () => {
      const event = buildEventOfType('grader_to_grader_anonymity_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconStandardsLine)
    })

    it('returns IconStandards for "grader_to_grader_anonymity_updated" events', () => {
      const event = buildEventOfType('grader_to_grader_anonymity_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconStandardsLine)
    })

    it('returns IconStandards for "grader_to_grader_comment_visibility_updated" events', () => {
      const event = buildEventOfType('grader_to_grader_comment_visibility_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconStandardsLine)
    })

    it('returns IconGradebook for "grades_posted" events', () => {
      const event = buildEventOfType('grades_posted')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconGradebookLine)
    })

    it('returns IconAdd for "provisional_grade_created" events', () => {
      const event = buildEventOfType('provisional_grade_created')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconAddLine)
    })

    it('returns IconTrash for "provisional_grade_deleted" events', () => {
      const event = buildEventOfType('provisional_grade_deleted')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconTrashLine)
    })

    it('returns IconEdit for "provisional_grade_selected" events', () => {
      const event = buildEventOfType('provisional_grade_selected')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconEdit for "provisional_grade_updated" events', () => {
      const event = buildEventOfType('provisional_grade_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconAdd for "rubric_created" events', () => {
      const event = buildEventOfType('rubric_created')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconAddLine)
    })

    it('returns IconTrash for "rubric_deleted" events', () => {
      const event = buildEventOfType('rubric_deleted')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconTrashLine)
    })

    it('returns IconEdit for "rubric_updated" events', () => {
      const event = buildEventOfType('rubric_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconStandards for "student_anonymity_updated" events', () => {
      const event = buildEventOfType('student_anonymity_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconStandardsLine)
    })

    it('returns IconAdd for "submission_comment_created" events', () => {
      const event = buildEventOfType('submission_comment_created')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconAddLine)
    })

    it('returns IconTrash for "submission_comment_deleted" events', () => {
      const event = buildEventOfType('submission_comment_deleted')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconTrashLine)
    })

    it('returns IconEdit for "submission_comment_updated" events', () => {
      const event = buildEventOfType('submission_comment_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconEdit for "submission_updated" events', () => {
      const event = buildEventOfType('submission_updated')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconEditLine)
    })

    it('returns IconQuestion for unknown events', () => {
      const event = buildEventOfType('unknown')
      expect(AuditTrailHelpers.iconFor(event)).toBe(IconQuestionLine)
    })
  })

  describe('.labelFor()', () => {
    it('returns a specific label for "assignment_created" events', () => {
      const event = buildEventOfType('assignment_created')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Assignment created')
    })

    it('returns a specific label for "assignment_muted" events', () => {
      const event = buildEventOfType('assignment_muted')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Assignment muted')
    })

    it('returns a specific labeled for "assignment_unmuted" events', () => {
      const event = buildEventOfType('assignment_unmuted')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Assignment unmuted')
    })

    it('returns a specific label for "assignment_updated" events', () => {
      const event = buildEventOfType('assignment_updated')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Assignment updated')
    })

    it('returns a specific label for "grader_count_updated" events', () => {
      const event = buildEventOfType('grader_count_updated', {}, {grader_count: 2})
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Grader count set to 2')
    })

    describe('for "grader_to_final_grader_anonymity_updated" events', () => {
      it('returns a specific label when the feature is enabled', () => {
        const payload = {grader_names_visible_to_final_grader: true}
        const event = buildEventOfType('grader_to_final_grader_anonymity_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual(
          'Grader names visible to final grader turned on',
        )
      })

      it('returns a specific label when the feature is disabled', () => {
        const payload = {grader_names_visible_to_final_grader: false}
        const event = buildEventOfType('grader_to_final_grader_anonymity_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual(
          'Grader names visible to final grader turned off',
        )
      })
    })

    describe('for "grader_to_grader_anonymity_updated" events', () => {
      it('returns a specific label when the feature is enabled', () => {
        const payload = {graders_anonymous_to_graders: true}
        const event = buildEventOfType('grader_to_grader_anonymity_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual('Graders anonymous to graders turned on')
      })

      it('returns a specific label when the feature is disabled', () => {
        const payload = {graders_anonymous_to_graders: false}
        const event = buildEventOfType('grader_to_grader_anonymity_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual('Graders anonymous to graders turned off')
      })
    })

    describe('for "grader_to_grader_comment_visibility_updated" events', () => {
      it('returns a specific label when the feature is enabled', () => {
        const payload = {grader_comments_visible_to_graders: true}
        const event = buildEventOfType('grader_to_grader_comment_visibility_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual(
          'Grader comments visible to graders turned on',
        )
      })

      it('returns a specific label when the feature is disabled', () => {
        const payload = {grader_comments_visible_to_graders: false}
        const event = buildEventOfType('grader_to_grader_comment_visibility_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual(
          'Grader comments visible to graders turned off',
        )
      })
    })

    it('returns a specific label for "grades_posted" events', () => {
      const event = buildEventOfType('grades_posted')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Grades posted')
    })

    it('returns a specific label for "provisional_grade_created" events', () => {
      const event = buildEventOfType('provisional_grade_created')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Provisional grade created')
    })

    it('returns a specific label for "provisional_grade_deleted" events', () => {
      const event = buildEventOfType('provisional_grade_deleted')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Provisional grade deleted')
    })

    it('returns a specific label for "provisional_grade_selected" events', () => {
      const event = buildEventOfType('provisional_grade_selected')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Provisional grade selected')
    })

    it('returns a specific label for "provisional_grade_updated" events', () => {
      const event = buildEventOfType('provisional_grade_updated')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Provisional grade updated')
    })

    it('returns a specific label for "rubric_created" events', () => {
      const event = buildEventOfType('rubric_created')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Rubric created')
    })

    it('returns a specific label for "rubric_deleted" events', () => {
      const event = buildEventOfType('rubric_deleted')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Rubric deleted')
    })

    it('returns a specific label for "rubric_updated" events', () => {
      const event = buildEventOfType('rubric_updated')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Rubric updated')
    })

    describe('for "student_anonymity_updated" events', () => {
      it('returns a specific label when the feature is enabled', () => {
        const payload = {anonymous_grading: true}
        const event = buildEventOfType('student_anonymity_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual('Anonymous turned on')
      })

      it('returns a specific label when the feature is disabled', () => {
        const payload = {anonymous_grading: false}
        const event = buildEventOfType('student_anonymity_updated', {}, payload)
        expect(AuditTrailHelpers.labelFor(event)).toEqual('Anonymous turned off')
      })
    })

    it('returns a specific label for "submission_comment_created" events', () => {
      const event = buildEventOfType('submission_comment_created')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Submission comment created')
    })

    it('returns a specific label for "submission_comment_deleted" events', () => {
      const event = buildEventOfType('submission_comment_deleted')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Submission comment deleted')
    })

    it('returns a specific label for "submission_comment_updated" events', () => {
      const event = buildEventOfType('submission_comment_updated')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Submission comment updated')
    })

    it('returns a specific label for "submission_updated" events', () => {
      const event = buildEventOfType('submission_updated')
      expect(AuditTrailHelpers.labelFor(event)).toEqual('Submission updated')
    })

    it('returns "Unknown event" for unknown events', () => {
      const event = buildEventOfType('unknown')
      expect(AuditTrailHelpers.labelFor(event)).toBe('Unknown event')
    })
  })

  describe('.snippetFor()', () => {
    it('returns null for unknown events', () => {
      const event = buildEventOfType('unknown')
      expect(AuditTrailHelpers.snippetFor(event)).toBeNull()
    })

    it('returns the comment for "submission_comment_created" events', () => {
      const event = buildEventOfType('submission_comment_created', {}, {comment: 'Good job!'})
      expect(AuditTrailHelpers.snippetFor(event)).toEqual('Good job!')
    })

    it('returns the comment for "submission_comment_updated" events', () => {
      const event = buildEventOfType('submission_comment_updated', {}, {comment: 'Good job!'})
      expect(AuditTrailHelpers.snippetFor(event)).toEqual('Good job!')
    })

  })

  describe('.roleLabelFor()', () => {
    it('returns a suitable label for a user of type "grader"', () => {
      const creator = {id: '1101', name: 'An unassuming grader', role: 'grader'}
      expect(AuditTrailHelpers.roleLabelFor(creator)).toEqual('Grader')
    })

    it('returns a suitable label for a creator of type "student"', () => {
      const creator = {id: '1101', name: 'A froward student', role: 'student'}
      expect(AuditTrailHelpers.roleLabelFor(creator)).toEqual('Student')
    })

    it('returns a suitable label for a creator of type "final_grader"', () => {
      const creator = {id: '1101', name: 'A grader who brooks no opposition', role: 'final_grader'}
      expect(AuditTrailHelpers.roleLabelFor(creator)).toEqual('Final Grader')
    })

    it('returns a suitable label for a creator of type "admin"', () => {
      const creator = {id: '1101', name: 'A pleonectic administrator', role: 'admin'}
      expect(AuditTrailHelpers.roleLabelFor(creator)).toEqual('Administrator')
    })

    it('returns a suitable label for a creator with an unrecognized role', () => {
      const creator = {id: '1101', name: 'An incorrigible miscreant', role: 'miscreant'}
      expect(AuditTrailHelpers.roleLabelFor(creator)).toEqual('Unknown Role')
    })

    it('returns a suitable label if the role field is missing', () => {
      const creator = {id: '1101', name: 'No one, no one at all'}
      expect(AuditTrailHelpers.roleLabelFor(creator)).toEqual('Unknown Role')
    })
  })

  describe('.creatorNameFor()', () => {
    it('returns the name of the user', () => {
      const creator = {id: '1101', name: 'Unicorn Bulldog', type: 'user'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Unicorn Bulldog')
    })

    it('returns the name appended with (Quiz) for a quiz', () => {
      const creator = {id: '1101', name: 'Accessibility', type: 'quiz'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Accessibility (Quiz)')
    })

    it('returns the name appended with (LTI Tool) for a externalTool', () => {
      const creator = {id: '1101', name: 'Pizza', type: 'externalTool'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Pizza (LTI Tool)')
    })

    it('returns a suitable name if the name field is missing and its not a quiz or a tool', () => {
      const creator = {id: '1101', type: 'user'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Unknown User')
    })

    it('returns a suitable name if the name and type field are missing and its not a quiz or a tool', () => {
      const creator = {id: '1101'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Unknown User')
    })

    it('returns a suitable name if the name field is missing and its a quiz', () => {
      const creator = {id: '1101', type: 'quiz'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Unknown (Quiz)')
    })

    it('returns a suitable name if the name field is missing and its an externalTool', () => {
      const creator = {id: '1101', type: 'externalTool'}
      expect(AuditTrailHelpers.creatorNameFor(creator)).toEqual('Unknown (LTI Tool)')
    })
  })
})
