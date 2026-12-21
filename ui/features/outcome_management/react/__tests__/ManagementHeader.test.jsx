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

import React from 'react'
import {act, render as rtlRender, fireEvent} from '@testing-library/react'
import ManagementHeader from '../ManagementHeader'
import OutcomesContext from '@canvas/outcomes/react/contexts/OutcomesContext'
import CreateOutcomeModal from '../CreateOutcomeModal'
import {MockedProvider} from '@apollo/client/testing'
import {createCache} from '../../../../shared/apollo-v3'
import {smallOutcomeTree} from '../../../../shared/outcomes/mocks/Management'

vi.mock('@canvas/rce/RichContentEditor')
vi.mock('../CreateOutcomeModal')
CreateOutcomeModal.mockImplementation(({starterGroupId = ''}) => (
  <div>
    CreateOutcomeModal <span>{starterGroupId}</span>
  </div>
))
vi.useFakeTimers()

let cache

const render = (
  children,
  {
    contextType = 'Account',
    contextId = '1',
    isMobileView = false,
    canManage = true,
    renderer = rtlRender,
    mocks = [],
  } = {},
) => {
  return renderer(
    <OutcomesContext.Provider value={{env: {isMobileView, canManage, contextType, contextId}}}>
      <MockedProvider cache={cache} mocks={mocks}>
        {children}
      </MockedProvider>
    </OutcomesContext.Provider>,
  )
}

describe('ManagementHeader', () => {
  let handleAddOutcomesMock
  let setTargetGroupIdsToRefetchMock
  let setImportsTargetGroupMock
  const defaultProps = (props = {}) => ({
    handleAddOutcomes: handleAddOutcomesMock,
    setTargetGroupIdsToRefetch: setTargetGroupIdsToRefetchMock,
    importsTargetGroup: {},
    setImportsTargetGroup: setImportsTargetGroupMock,
    canManage: true,
    ...props,
  })

  beforeEach(() => {
    handleAddOutcomesMock = vi.fn()
    setTargetGroupIdsToRefetchMock = vi.fn()
    setImportsTargetGroupMock = vi.fn()
    cache = createCache()
  })

  afterEach(() => {
    vi.clearAllMocks()
  })

  it('renders Outcomes title', () => {
    const {getByText} = render(<ManagementHeader {...defaultProps()} />)
    expect(getByText('Outcomes')).toBeInTheDocument()
  })

  it('renders Action Buttons', () => {
    const {getByText} = render(<ManagementHeader {...defaultProps()} />)
    expect(getByText('Create')).toBeInTheDocument()
    expect(getByText('Find')).toBeInTheDocument()
  })

  describe('User does not have manage_outcomes permissions', () => {
    it('Create button does not appear', () => {
      const {queryByText} = render(<ManagementHeader {...defaultProps()} />, {
        canManage: false,
      })
      expect(queryByText('Create')).not.toBeInTheDocument()
    })

    it('Find button does not appear', () => {
      const {queryByText} = render(<ManagementHeader {...defaultProps()} />, {
        canManage: false,
      })
      expect(queryByText('Find')).not.toBeInTheDocument()
    })
  })

  it('opens FindOutcomesModal when Find button is clicked', async () => {
    const {getByText} = render(<ManagementHeader {...defaultProps()} />)
    fireEvent.click(getByText('Find'))
    await act(async () => vi.runAllTimers())
    expect(getByText('Add Outcomes to Account')).toBeInTheDocument()
  })

  it('calls handleAddOutcomes when the Find Modal is closed', async () => {
    const {getByText} = render(<ManagementHeader {...defaultProps()} />)
    fireEvent.click(getByText('Find'))
    fireEvent.click(getByText('Close'))
    expect(handleAddOutcomesMock).toHaveBeenCalled()
  })

  it('opens CreateOutcomeModal when Create button is clicked', async () => {
    const {getByText} = render(<ManagementHeader {...defaultProps()} />)
    fireEvent.click(getByText('Create'))
    await act(async () => vi.runAllTimers())
    expect(CreateOutcomeModal).toHaveBeenCalled()
    expect(getByText('CreateOutcomeModal')).toBeInTheDocument()
  })

  describe('Responsiveness', () => {
    it('renders only the Add Button', () => {
      const {getByText} = render(<ManagementHeader {...defaultProps()} />, {
        isMobileView: true,
      })
      expect(getByText('Add')).toBeInTheDocument()
    })

    it("doesn't render the Add button if the user can't manage outcomes", () => {
      const {queryByText} = render(<ManagementHeader {...defaultProps()} />, {
        isMobileView: true,
        canManage: false,
      })
      expect(queryByText('Add')).not.toBeInTheDocument()
    })

    it('renders the Menu Items', () => {
      const {getByText} = render(<ManagementHeader {...defaultProps()} />, {
        isMobileView: true,
      })
      fireEvent.click(getByText('Add'))
      expect(getByText('Create')).toBeInTheDocument()
      expect(getByText('Find')).toBeInTheDocument()
    })

    it('opens FindOutcomesModal when Find Menu Item is clicked', async () => {
      const {getByText} = render(<ManagementHeader {...defaultProps()} />, {
        isMobileView: true,
      })
      fireEvent.click(getByText('Add'))
      fireEvent.click(getByText('Find'))
      await act(async () => vi.runAllTimers())
      expect(getByText('Add Outcomes to Account')).toBeInTheDocument()
    })

    it('opens CreateOutcomeModal when Create Menu Item is clicked', async () => {
      const {getByText} = render(<ManagementHeader {...defaultProps()} />, {
        isMobileView: true,
      })
      fireEvent.click(getByText('Add'))
      fireEvent.click(getByText('Create'))
      await act(async () => vi.runAllTimers())
      expect(CreateOutcomeModal).toHaveBeenCalled()
      expect(getByText('CreateOutcomeModal')).toBeInTheDocument()
    })
  })

  describe('Drilldown', () => {
    it('renders CreateOutcomeModal with starterGroupId if lhsGroupId is provided', async () => {
      const lhsGroupId = 'starter group id'

      const {queryByText} = render(<ManagementHeader {...defaultProps({lhsGroupId})} />, {
        mocks: smallOutcomeTree(),
      })
      await act(async () => vi.runOnlyPendingTimers())
      fireEvent.click(queryByText('Create'))
      await act(async () => vi.runOnlyPendingTimers())
      expect(queryByText(lhsGroupId)).toBeInTheDocument()
    })
  })
})
