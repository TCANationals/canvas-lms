/*
 * Copyright (C) 2017 - present Instructure, Inc.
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
import moment from 'moment-timezone'
import {
  transformApiToInternalItem,
  transformInternalToApiItem,
  transformInternalToApiOverride,
  transformPlannerNoteApiToInternalItem,
  transformApiToInternalGrade,
  buildURL,
  getContextCodesFromState,
} from '../apiUtils'

const courses = [
  {
    id: '1',
    shortName: 'blah',
    image: 'blah_url',
    color: '#abffaa',
  },
]
const groups = [
  {
    id: '9',
    assetString: 'group_9',
    name: 'group9',
    color: '#ffeeee',
    url: '/groups/9',
  },
]

const addContextInfo = resp =>
  resp.course_id
    ? {
        context_name: `course name for course id ${resp.course_id}`,
        context_image: `https://example.com/course/${resp.course_id}/image`,
        ...resp,
      }
    : resp

function makeApiResponse(overrides = {}, assignmentOverrides = {}) {
  return addContextInfo({
    plannable_id: '10',
    context_type: 'Course',
    course_id: '1',
    type: 'submitting',
    ignore: `/api/v1/users/self/todo/assignment_10/submitting?permanent=0`,
    ignore_permanently: `/api/v1/users/self/todo/assignment_10/submitting?permanent=1`,
    planner_override: null,
    plannable_type: 'assignment',
    plannable: makeAssignment(assignmentOverrides),
    submissions: false,
    new_activity: false,
    plannable_date: '2018-03-27T18:58:51Z',
    ...overrides,
  })
}

function makePlannerNoteApiResponse(overrides = {}) {
  return addContextInfo({
    id: 14,
    todo_date: '2017-06-21T18:58:51Z',
    title: 'abc123',
    details: 'asdfasdfasdf',
    user_id: 5,
    course_id: null,
    workflow_state: 'active',
    created_at: '2017-06-21T18:58:57Z',
    updated_at: '2017-06-21T18:58:57Z',
    ...overrides,
  })
}

function makePlannerNote(overrides = {}) {
  return {
    id: 10,
    todo_date: '2017-05-19T05:59:59Z',
    title: 'Some To Do Note',
    details: 'Some To Do Note Details :)',
    user_id: '1',
    course_id: '1',
    ...overrides,
  }
}

function makeAssignment(overrides = {}) {
  return {
    id: '10',
    due_at: '2017-05-19T05:59:59Z',
    points_possible: 100,
    created_at: '2017-05-15T14:36:03Z',
    updated_at: '2017-05-15T16:20:35Z',
    title: '',
    restrict_quantitative_data: false,
    ...overrides,
  }
}

function makeWikiPage(overrides = {}) {
  return {
    id: '1',
    title: 'wiki_page title',
    created_at: '2017-06-16 10:08:00Z',
    url: 'wiki-page-title',
    todo_date: '2017-06-16 10:08:00Z',
    updated_at: '2017-06-16 10:08:00Z',
    ...overrides,
  }
}

function makeAssessmentRequest(_overrides = {}) {
  return {
    workflow_state: 'assigned',
  }
}

describe('transformApiToInternalItem', () => {
  it('extracts and transforms the proper data for responses containing a status', () => {
    const apiResponse = makeApiResponse({
      submissions: {
        graded: true,
        has_feedback: true,
      },
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.status).toEqual({
      graded: true,
      has_feedback: true,
    })
  })

  it('extracts and transforms the proper data for a quiz response', () => {
    const apiResponse = makeApiResponse({
      plannable_type: 'quiz',
      plannable: makeAssignment({
        title: 'How to make friends',
      }),
      html_url: '/courses/1/assignments/10',
    })
    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('Quiz')
    expect(result.title).toBe('How to make friends')
    expect(result.html_url).toBe('/courses/1/assignments/10')
    expect(result.id).toBe('10')
    expect(result.uniqueId).toBe('quiz-10')
    expect(result.context).toEqual({
      id: '1',
      type: 'Course',
      title: 'blah',
      image_url: 'blah_url',
      color: '#abffaa',
      url: undefined,
    })
    expect(result.completed).toBe(false)
    expect(result.points).toBe(100)
  })

  it('extracts and transforms the proper data for an assignment response', () => {
    const apiResponse = makeApiResponse({
      plannable_type: 'assignment',
      plannable: makeAssignment({
        points_possible: 50,
        title: 'How to be neutral',
        todo_date: undefined,
      }),
      html_url: '/courses/1/assignments/10',
    })
    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('Assignment')
    expect(result.title).toBe('How to be neutral')
    expect(result.html_url).toBe('/courses/1/assignments/10')
    expect(result.id).toBe('10')
    expect(result.uniqueId).toBe('assignment-10')
    expect(result.points).toBe(50)
    expect(result.dateStyle).toBe('due') // no todo_date, so uses due date
    expect(result.context).toEqual({
      id: '1',
      type: 'Course',
      title: 'blah',
      image_url: 'blah_url',
      color: '#abffaa',
      url: undefined,
    })
    expect(result.completed).toBe(false)
  })

  it('extracts and transforms the proper data for a planner_note response', () => {
    const apiResponse = makeApiResponse({
      context_type: undefined,
      course_id: undefined,
      plannable_type: 'planner_note',
      plannable: makePlannerNote(),
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('To Do')
    expect(result.title).toBe('Some To Do Note')
    expect(result.details).toBe('Some To Do Note Details :)')
    expect(result.id).toBe(10)
    expect(result.uniqueId).toBe('planner_note-10')
    expect(result.course_id).toBe('1') // from plannable.course_id
    expect(result.dateStyle).toBe('todo')
    expect(result.context).toEqual({
      id: '1',
      type: 'Course',
      title: 'blah',
      image_url: 'blah_url',
      color: '#abffaa',
      url: undefined,
    })
    expect(result.completed).toBe(false)
  })

  it('extracts and transforms the proper data for a planner_note response without an associated course', () => {
    const apiResponse = makeApiResponse({
      context_type: undefined,
      course_id: undefined,
      plannable_type: 'planner_note',
      plannable: makePlannerNote({
        course_id: undefined,
      }),
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('To Do')
    expect(result.title).toBe('Some To Do Note')
    expect(result.details).toBe('Some To Do Note Details :)')
    expect(result.id).toBe(10)
    expect(result.uniqueId).toBe('planner_note-10')
    expect(result.course_id).toBeUndefined()
    expect(result.context).toBeUndefined() // no associated course
    expect(result.dateStyle).toBe('todo')
    expect(result.completed).toBe(false)
  })

  it('extracts and transforms the ID for a wiki page repsonse', () => {
    const apiResponse = makeApiResponse({
      plannable_type: 'wiki_page',
      plannable: makeWikiPage({}),
    })
    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.id).toEqual('1')
  })

  it('extracts and transforms the proper date for a peer review', () => {
    // primarily testing that the internal item pulls its title from the assignment
    const apiResponse = makeApiResponse({
      plannable_type: 'assessment_request',
      plannable: {
        id: '1',
        title: 'review me',
      },
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('Peer Review')
    expect(result.title).toBe('review me')
    expect(result.id).toBe('1')
    expect(result.uniqueId).toBe('assessment_request-1')
    expect(result.context).toEqual({
      id: '1',
      type: 'Course',
      title: 'blah',
      image_url: 'blah_url',
      color: '#abffaa',
      url: undefined,
    })
    expect(result.completed).toBe(false)
  })

  it('extracts and transforms the proper data for a peer review sub-assignment', () => {
    const apiResponse = makeApiResponse({
      plannable_type: 'peer_review_sub_assignment',
      plannable: {
        id: '42',
        title: 'Assignment 1 Peer Review (2)',
        due_at: '2024-10-15T05:59:59Z',
        points_possible: 10,
        submission_types: 'peer_review',
      },
      html_url: '/courses/1/assignments/10/peer_reviews',
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('Peer Review Sub Assignment')
    expect(result.title).toBe('Assignment 1 Peer Review (2)')
    expect(result.id).toBe('42')
    expect(result.uniqueId).toBe('peer_review_sub_assignment-42')
    expect(result.html_url).toBe('/courses/1/assignments/10/peer_reviews')
    expect(result.context).toEqual({
      id: '1',
      type: 'Course',
      title: 'blah',
      image_url: 'blah_url',
      color: '#abffaa',
      url: undefined,
    })
  })

  it('adds the dateBucketMoment field', () => {
    const apiResponse = makeApiResponse({
      plannable_type: 'assignment',
      plannable_date: moment.tz('2017-05-24', 'Asia/Tokyo'),
      plannable: makeAssignment({
        due_at: moment.tz('2018-03-28', 'Asia/Tokyo'),
      }),
    })
    const result = transformApiToInternalItem(apiResponse, courses, groups, 'Europe/Paris')
    const expectedBucket = moment.tz('2017-05-23', 'Europe/Paris')
    expect(result.dateBucketMoment.isSame(expectedBucket)).toBeTruthy()
  })

  it('handles items without context (notes to self)', () => {
    const apiResponse = makeApiResponse()
    delete apiResponse.context
    delete apiResponse.context_type
    delete apiResponse.course_id
    const result = transformApiToInternalItem(apiResponse, courses, groups, 'Europe/Paris')
    expect(result).toMatchObject({id: '10'})
  })

  it('throws if the timezone parameter is missing', () => {
    expect(() => transformApiToInternalItem({}, [])).toThrow()
  })

  it('uses context_name from API response when course is not in local courses array', () => {
    const apiResponse = makeApiResponse({
      course_id: 999,
      plannable_type: 'planner_note',
      plannable: makePlannerNote({
        course_id: 999,
      }),
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('To Do')
    expect(result.title).toBe('Some To Do Note')
    expect(result.details).toBe('Some To Do Note Details :)')
    expect(result.id).toBe(10)
    expect(result.uniqueId).toBe('planner_note-10')
    expect(result.course_id).toBe(999)
    expect(result.context).toEqual({
      type: 'Course',
      id: 999,
      title: 'course name for course id 999',
      image_url: 'https://example.com/course/999/image',
      color: undefined,
      url: undefined,
    })
    expect(result.completed).toBe(false)
  })

  it('returns undefined context when course is not in local array and no context_name in API response', () => {
    const apiResponse = {
      plannable_id: '10',
      context_type: 'Course',
      course_id: 999,
      planner_override: null,
      plannable_type: 'planner_note',
      plannable: makePlannerNote({course_id: 999}),
      submissions: false,
      new_activity: false,
      plannable_date: '2018-03-27T18:58:51Z',
    }

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('To Do')
    expect(result.course_id).toBe(999)
    expect(result.context).toBeUndefined()
  })

  it('handles account-level group items', () => {
    const apiResponse = makeApiResponse({
      context_type: 'Group',
      group_id: '9',
      plannable_date: '2018-01-12T05:00:00Z',
      plannable_type: 'wiki_page',
      plannable: makeWikiPage({id: '25', html_url: '/groups/9/pages/25'}),
      html_url: '/groups/9/pages/25',
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')

    expect(result.type).toBe('Page')
    expect(result.title).toBe('wiki_page title')
    expect(result.html_url).toBe('/groups/9/pages/25')
    expect(result.id).toBe('25')
    expect(result.uniqueId).toBe('wiki_page-25')
    expect(result.context).toEqual({
      id: '9',
      type: 'Group',
      title: 'group9',
      image_url: undefined,
      color: '#ffeeee',
      url: '/groups/9',
    })
    expect(result.completed).toBe(false)
  })

  it('handles feedback', () => {
    const apiResponse = makeApiResponse({
      submissions: {
        feedback: 'hello world',
      },
    })

    const result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.feedback).toEqual('hello world')
  })

  it('sets completed correctly', () => {
    const apiResponse = makeApiResponse({
      submissions: {
        graded: true,
        has_feedback: true,
      },
    })
    // graded => not complete
    let result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeFalsy()

    // excused => not complete
    apiResponse.submissions.excused = true
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeFalsy()

    // submitted => complete
    apiResponse.submissions.submitted = true
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeTruthy()

    // submitted but redo requested
    apiResponse.submissions.redo_request = true
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeFalsy()
    apiResponse.submissions.redo_request = false

    // !submitted but user marked complete => complete
    apiResponse.submissions.submitted = false
    apiResponse.planner_override = {marked_complete: true}
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeTruthy()

    // submitted but user marked not complete => not complete
    apiResponse.submissions.submitted = true
    apiResponse.planner_override = {marked_complete: false}
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeFalsy()

    // assessment_request (they're different)
    // - assigned => not complete
    apiResponse.plannable = makeAssessmentRequest()
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeFalsy()

    // - assigned with completed override => complete
    apiResponse.planner_override = {marked_complete: true}
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeTruthy()

    // - completed with no override => complete
    apiResponse.plannable.workflow_state = 'completed'
    apiResponse.planner_override = null
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeTruthy()

    // - completed with incomplete override => not complete
    apiResponse.planner_override = {marked_complete: false}
    result = transformApiToInternalItem(apiResponse, courses, groups, 'UTC')
    expect(result.completed).toBeFalsy()
  })
})

describe('transformInternalToApiItem', () => {
  it('transforms items without a context', () => {
    const internalItem = {
      id: '42',
      date: '2017-05-25',
      title: 'an item',
      details: 'item details',
    }
    const result = transformInternalToApiItem(internalItem)
    expect(result).toMatchObject({
      id: '42',
      todo_date: '2017-05-25',
      title: 'an item',
      details: 'item details',
    })
  })

  it('transforms context information', () => {
    const internalItem = {
      context: {
        id: '42',
      },
    }
    expect(transformInternalToApiItem(internalItem)).toMatchObject({
      context_type: 'Course',
      course_id: '42',
    })
  })
})

describe('transformInternalToApiOverride', () => {
  it('gets override data from an internal item', () => {
    const internalItem = {
      id: '42',
      overrideId: '52',
      type: 'Assignment',
      completed: false,
    }
    const result = transformInternalToApiOverride(internalItem, '1')
    expect(result).toMatchObject({
      id: '52',
      plannable_id: '42',
      plannable_type: 'assignment',
      user_id: '1',
      marked_complete: false,
    })
  })

  it('graded items should give plannable_id as assignment ID and plannable_type as assignment', () => {
    const internalItem = {
      id: '42',
      overrideId: null,
      type: 'Quiz',
      overrideAssignId: '10',
      completed: false,
    }
    const result = transformInternalToApiOverride(internalItem, '1')
    expect(result).toMatchObject({
      id: null,
      plannable_id: '10',
      plannable_type: 'assignment',
      user_id: '1',
      marked_complete: false,
    })
  })

  it('non-graded non-assignment items should give their own ids and types', () => {
    const internalItem = {
      id: '42',
      overrideId: null,
      type: 'Page',
      overrideAssignId: null,
      completed: false,
    }
    const result = transformInternalToApiOverride(internalItem, '1')
    expect(result).toMatchObject({
      id: null,
      plannable_id: '42',
      plannable_type: 'wiki_page',
      user_id: '1',
      marked_complete: false,
    })
  })

  it('correctly maps all item types to API types', () => {
    const typeMap = [
      {internal: 'Quiz', api: 'quiz'},
      {internal: 'Assignment', api: 'assignment'},
      {internal: 'Page', api: 'wiki_page'},
      {internal: 'To Do', api: 'planner_note'},
      {internal: 'Peer Review', api: 'assessment_request'},
    ]

    typeMap.forEach(({internal, api}) => {
      const internalItem = {
        id: '42',
        overrideId: null,
        type: internal,
        overrideAssignId: null,
        completed: false,
      }
      const result = transformInternalToApiOverride(internalItem, '1')
      expect(result.plannable_type).toBe(api)
    })
  })
})

describe('transformPlannerNoteApiToInternalItem', () => {
  it('transforms the planner note response to the internal item', () => {
    const apiResponse = makePlannerNoteApiResponse()
    const internalItem = transformPlannerNoteApiToInternalItem(apiResponse, courses, 'UTC')

    expect(internalItem.type).toBe('To Do')
    expect(internalItem.title).toBe('abc123')
    expect(internalItem.details).toBe('asdfasdfasdf')
    expect(internalItem.id).toBe(14)
    expect(internalItem.uniqueId).toBe('planner_note-14')
    expect(internalItem.course_id).toBeNull()
    expect(internalItem.context).toEqual({})
    expect(internalItem.completed).toBe(false)
    expect(internalItem.dateStyle).toBeUndefined()
  })

  it('transforms the planner note response to an internal item when the planner note has an associated course', () => {
    const apiResponse = makePlannerNoteApiResponse({course_id: '1'})
    const internalItem = transformPlannerNoteApiToInternalItem(apiResponse, courses, 'UTC')

    expect(internalItem.type).toBe('To Do')
    expect(internalItem.title).toBe('abc123')
    expect(internalItem.details).toBe('asdfasdfasdf')
    expect(internalItem.id).toBe(14)
    expect(internalItem.uniqueId).toBe('planner_note-14')
    expect(internalItem.course_id).toBe('1')
    expect(internalItem.context).toEqual({
      id: '1',
      type: 'Course',
      title: 'blah',
      image_url: 'blah_url',
      color: '#abffaa',
      url: undefined,
    })
    expect(internalItem.completed).toBe(false)
    expect(internalItem.dateStyle).toBeUndefined()
  })
})

describe('transformApiToInternalGrade', () => {
  it('transforms with grading periods', () => {
    const result = transformApiToInternalGrade({
      id: '42',
      has_grading_periods: true,
      enrollments: [
        {
          computed_current_score: 34.42,
          computed_current_grade: 'F',
          current_period_computed_current_score: 42.34,
          current_period_computed_current_grade: 'D',
        },
      ],
    })

    expect(result.courseId).toBe('42')
    expect(result.hasGradingPeriods).toBe(true)
    expect(result.score).toBe(42.34) // Uses current period score when grading periods exist
    expect(result.grade).toBe('D') // Uses current period grade when grading periods exist
    expect(result.restrictQuantitativeData).toBeUndefined()
    expect(result.scoreThasWasCoercedToLetterGrade).toBeUndefined()
  })

  it('transforms without grading periods', () => {
    const result = transformApiToInternalGrade({
      id: '42',
      has_grading_periods: false,
      enrollments: [
        {
          computed_current_score: 34.42,
          computed_current_grade: 'F',
          current_period_computed_current_score: 42.34,
          current_period_computed_current_grade: 'D',
        },
      ],
    })

    expect(result.courseId).toBe('42')
    expect(result.hasGradingPeriods).toBe(false)
    expect(result.score).toBe(34.42) // Uses overall score when no grading periods
    expect(result.grade).toBe('F') // Uses overall grade when no grading periods
    expect(result.restrictQuantitativeData).toBeUndefined()
    expect(result.scoreThasWasCoercedToLetterGrade).toBeUndefined()
  })
})

describe('buildURL', () => {
  it('returns a url with params in the expected order', () => {
    const url = buildURL('/here/there', {
      course_ids: ['50', '7'],
      context_codes: ['g_30', 'g_5'],
      per_page: 'e',
      order: 'd',
      filter: 'c',
      include: 'i',
      end_date: 'b',
      start_date: 'a',
    })
    expect(url).toStrictEqual(
      '/here/there?start_date=a&end_date=b&include=i&filter=c&order=d&per_page=e&context_codes%5B%5D=g_5&context_codes%5B%5D=g_30&course_ids%5B%5D=7&course_ids%5B%5D=50',
    )
  })

  it('appends unordered params to the end', () => {
    const url1 = buildURL('/here/there', {
      filter: 'c',
      start_date: 'a',
      foo: 'bar',
    })
    expect(url1).toStrictEqual('/here/there?start_date=a&filter=c&foo=bar')
    const url2 = buildURL('/here/there', {
      filter: 'c',
      start_date: 'a',
      foo: ['bar', 'baz'],
    })
    expect(url2).toStrictEqual('/here/there?start_date=a&filter=c&foo%5B%5D=bar&foo%5B%5D=baz')
  })

  it('omits undefined and null params', () => {
    const url1 = buildURL('/here/there', {
      filter: undefined,
      start_date: 'a',
    })
    expect(url1).toStrictEqual('/here/there?start_date=a')
    const url2 = buildURL('/here/there', {
      foo: null,
      start_date: 'a',
    })
    expect(url2).toStrictEqual('/here/there?start_date=a')
  })
})

describe('getContextCodesFromState', () => {
  it('returns context codes in sorted order', () => {
    expect(
      getContextCodesFromState({
        courses: [{id: '20'}, {id: '4'}],
      }),
    ).toStrictEqual(['course_4', 'course_20'])
  })
})
