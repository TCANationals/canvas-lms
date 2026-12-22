/*
 * Copyright (C) 2021 - present Instructure, Inc.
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
 *
 */

import moment from 'moment-timezone'

export const GRADING_PERIODS = [
  {
    id: '1',
    title: 'Spring 2020',
    start_date: '2020-01-01T07:00:00Z',
    end_date: '2020-07-01T06:59:59Z',
    workflow_state: 'active',
  },
  {
    id: '2',
    title: 'Fall 2020',
    start_date: '2020-07-01T07:00:00Z',
    end_date: '2021-01-01T06:59:59Z',
    workflow_state: 'active',
  },
  {
    id: '3',
    title: 'Fall 2019',
    start_date: '2019-07-01T07:00:00Z',
    end_date: '2020-01-01T06:59:59Z',
    workflow_state: 'deleted',
  },
]

export const MOCK_CARDS = [
  {
    id: '1',
    assetString: 'course_1',
    href: '/courses/1',
    shortName: 'Economics 101',
    originalName: 'UGLY-SIS-ECON-101',
    color: 'yellow',
    courseCode: 'ECON-001',
    enrollmentState: 'active',
    isHomeroom: false,
    isK5Subject: true,
    canManage: true,
    published: true,
  },
  {
    id: '2',
    assetString: 'course_2',
    href: '/courses/2',
    shortName: 'Home Room',
    originalName: 'UGLY-SIS-HOMEROOM-007',
    color: 'blue',
    courseCode: 'HOME-001',
    enrollmentState: 'active',
    isHomeroom: true,
    isK5Subject: false,
    canManage: true,
    published: false,
  },
  {
    id: '3',
    assetString: 'course_3',
    href: '/courses/3',
    shortName: 'The Maths',
    originalName: 'UGLY-SIS-BEG-ALG-101',
    color: 'red',
    courseCode: 'DA-MATHS',
    enrollmentState: 'invited',
    isHomeroom: false,
    isK5Subject: true,
    canManage: true,
    published: true,
  },
]

export const MOCK_CARDS_2 = [
  {
    id: '23',
    assetString: 'course_23',
    href: '/courses/23',
    shortName: 'Economics 203',
    originalName: 'UGLY-SIS-ECON-203',
    color: 'yellow',
    courseCode: 'ECON-203',
    enrollmentState: 'active',
    isHomeroom: false,
    isK5Subject: true,
    canManage: true,
    published: true,
  },
]

export const MOCK_PLANNER_ITEM = [
  {
    context_name: 'Course2',
    context_type: 'Course',
    course_id: '1',
    html_url: '/courses/2/assignments/15',
    new_activity: false,
    plannable: {
      created_at: '2021-03-16T17:17:17Z',
      due_at: moment()?.toISOString(),
      id: '15',
      points_possible: 10,
      title: 'Assignment 15',
      updated_at: '2021-03-16T17:31:52Z',
    },
    plannable_date: moment()?.toISOString(),
    plannable_id: '15',
    plannable_type: 'assignment',
    planner_override: null,
    submissions: {
      excused: false,
      graded: false,
      has_feedback: false,
      late: false,
      missing: true,
      needs_grading: false,
      redo_request: false,
      submitted: false,
    },
  },
]

export const MOCK_QUERY_CARDS_RESPONSE = {
  legacyNode: {
    favoriteCoursesConnection: {
      nodes: [
        {
          _id: '1',
          dashboardCard: {
            id: '1',
            assetString: 'course_1',
            href: '/courses/1',
            shortName: 'Economics 101',
            originalName: 'UGLY-SIS-ECON-101',
            color: 'yellow',
            courseCode: 'ECON-001',
            enrollmentState: 'active',
            isHomeroom: false,
            isK5Subject: true,
            canManage: true,
            published: true,
            term: {
              id: 'VGVybS0x',
              name: "fake term's name",
            },
          },
        },
        {
          _id: '2',
          dashboardCard: {
            id: '2',
            assetString: 'course_2',
            href: '/courses/2',
            shortName: 'Home Room',
            originalName: 'UGLY-SIS-HOMEROOM-007',
            color: 'blue',
            courseCode: 'HOME-001',
            enrollmentState: 'active',
            isHomeroom: true,
            isK5Subject: false,
            canManage: true,
            published: false,
            term: {
              id: 'VGVybS0x',
              name: "fake term's name",
            },
          },
        },
        {
          _id: '3',
          dashboardCard: {
            id: '3',
            assetString: 'course_3',
            href: '/courses/3',
            shortName: 'The Maths',
            originalName: 'UGLY-SIS-BEG-ALG-101',
            color: 'red',
            courseCode: 'DA-MATHS',
            enrollmentState: 'invited',
            isHomeroom: false,
            isK5Subject: true,
            canManage: true,
            published: true,
            term: {
              id: 'VGVybS0x',
              name: "fake term's name",
            },
          },
        },
      ],
    },
  },
}
