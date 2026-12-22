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
 */

import {showFlashError} from '@instructure/platform-alerts'
import {CardDashboardLoader} from '@canvas/dashboard-card'
import {useFetchDashboardCards} from '@canvas/dashboard-card/dashboardCardQueries'
import {handleDashboardCardError} from '@canvas/dashboard-card/util/dashboardUtils'
import {useScope as createI18nScope} from '@canvas/i18n'
import K5DashboardContext from '@canvas/k5/react/K5DashboardContext'
import K5Tabs, {scrollElementIntoViewIfCoveredByHeader} from '@canvas/k5/react/K5Tabs'
import ResourcesPage from '@canvas/k5/react/ResourcesPage'
import SchedulePage from '@canvas/k5/react/SchedulePage'
import usePlanner from '@canvas/k5/react/hooks/usePlanner'
import useTabState from '@canvas/k5/react/hooks/useTabState'
import {
  TAB_IDS,
  saveElementaryDashboardPreference,
} from '@canvas/k5/react/utils'
import {mapStateToProps} from '@canvas/k5/redux/redux-helpers'
import {responsiviser, store} from '@canvas/planner'
import {reloadWindow} from '@canvas/util/globalUtils'
import {IconButton} from '@instructure/ui-buttons'
import {Flex} from '@instructure/ui-flex'
import {Heading} from '@instructure/ui-heading'
import {
  IconBankLine,
  IconCalendarMonthLine,
  IconCheckDarkSolid,
  IconHomeLine,
  IconMoreLine,
  IconStarLightLine,
} from '@instructure/ui-icons'
import {Menu} from '@instructure/ui-menu'
import {View} from '@instructure/ui-view'
import PropTypes from 'prop-types'
import React, {useEffect, useState} from 'react'
import {Provider, connect} from 'react-redux'
import {GradesPage} from './GradesPage'
import HomeroomPage from './HomeroomPage'
import {TodosPage} from './TodosPage'

const I18n = createI18nScope('k5_dashboard')

const DASHBOARD_TABS = [
  {
    id: TAB_IDS.HOMEROOM,
    icon: IconHomeLine,
    label: I18n.t('Homeroom'),
  },
  {
    id: TAB_IDS.SCHEDULE,
    icon: IconCalendarMonthLine,
    label: I18n.t('Schedule'),
  },
  {
    id: TAB_IDS.GRADES,
    icon: IconStarLightLine,
    label: I18n.t('Grades'),
  },
  {
    id: TAB_IDS.RESOURCES,
    icon: IconBankLine,
    label: I18n.t('Resources'),
  },
  {
    id: TAB_IDS.TODO,
    icon: IconCheckDarkSolid,
    label: I18n.t('To Do'),
  },
]

const K5DashboardOptionsMenu = ({onDisableK5Dashboard}) => {
  return (
    <Menu
      trigger={
        <IconButton
          renderIcon={IconMoreLine}
          withBackground={false}
          withBorder={false}
          data-testid="k5-dashboard-options"
          screenReaderLabel={I18n.t('Dashboard Options')}
        />
      }
    >
      <Menu.Group
        label={I18n.t('Dashboard View')}
        onSelect={onDisableK5Dashboard}
        selected={['elementary']}
      >
        <Menu.Item value="classic">{I18n.t('Classic View')}</Menu.Item>
        <Menu.Item value="elementary">{I18n.t('Homeroom View')}</Menu.Item>
      </Menu.Group>
    </Menu>
  )
}

const toRenderTabs = (currentUserRoles, hideGradesTabForStudents) => {
  const roles = new Set(currentUserRoles)

  const isTeacher = roles.has('teacher')
  const isAdmin = roles.has('admin')
  const isStudent = roles.has('student')

  const canSeeTodo = isTeacher
  const canSeeGrades = isTeacher || isAdmin || (isStudent && !hideGradesTabForStudents)

  return DASHBOARD_TABS.filter(({id}) => {
    switch (id) {
      case TAB_IDS.TODO:
        return canSeeTodo
      case TAB_IDS.GRADES:
        return canSeeGrades
      default:
        return true
    }
  })
}

const K5Dashboard = ({
  assignmentsDueToday,
  assignmentsMissing,
  assignmentsCompletedForToday,
  createPermission,
  restrictCourseCreation,
  viewableAccountIds,
  currentUser,
  currentUserRoles,
  timeZone,
  defaultTab = TAB_IDS.HOMEROOM,
  plannerEnabled = false,
  responsiveSize = 'large',
  hideGradesTabForStudents = false,
  openTodosInNewTab,
  loadingOpportunities,
}) => {
  const availableTabs = toRenderTabs(currentUserRoles, hideGradesTabForStudents)
  const {activeTab, currentTab, handleTabChange} = useTabState(defaultTab, availableTabs)
  const [cards, setCards] = useState(null)
  const [cardsSettled, setCardsSettled] = useState(false)
  const [tabsRef, setTabsRef] = useState(null)
  const plannerInitialized = usePlanner({
    plannerEnabled,
    isPlannerActive: () => activeTab.current === TAB_IDS.SCHEDULE,
    focusFallback: tabsRef,
  })
  const canDisableElementaryDashboard = currentUserRoles.some(r => ['admin', 'teacher'].includes(r))

  const loadCardDashboardCallBack = (dc, cardsFinishedLoading) => {
    const activeCards = dc.filter(({enrollmentState}) => enrollmentState !== 'invited')
    setCards(activeCards)
    if (cardsFinishedLoading) {
      setCardsSettled(true)
    }
  }

  useEffect(() => {
    if (!ENV?.FEATURES?.dashboard_graphql_integration) {
      const dcl = new CardDashboardLoader()
      dcl.loadCardDashboard(loadCardDashboardCallBack)
    }
  }, [])

  const {
    data: dashCardData,
    isSuccess: dashCardSuccess,
    isError: isDashCardError,
    error: dashCardError,
  } = useFetchDashboardCards(currentUser.id)

  useEffect(() => {
    if (dashCardSuccess && dashCardData) {
      try {
        loadCardDashboardCallBack(dashCardData, true)
      } catch (err) {
        handleDashboardCardError(err)
      }
    } else if (isDashCardError) {
      handleDashboardCardError(dashCardError)
    }
  }, [dashCardSuccess, dashCardData, dashCardError, isDashCardError])

  const handleDisableK5Dashboard = (e, [newView]) => {
    if (newView === 'classic') {
      saveElementaryDashboardPreference(true)
        .then(() => reloadWindow())
        .catch(showFlashError(I18n.t('Failed to opt-out of the Canvas for Elementary dashboard')))
    }
  }

  const renderDashboardHeader = sticky => {
  const showingAdditionalOptions = canDisableElementaryDashboard
    const additionalOptions = (
      <>
        {canDisableElementaryDashboard && (
          <Flex.Item>
            <K5DashboardOptionsMenu onDisableK5Dashboard={handleDisableK5Dashboard} />
          </Flex.Item>
        )}
      </>
    )
    const welcomeMessage = I18n.t('Welcome, %{name}!', {name: currentUser.display_name})
    return (
      <View as="div" margin={`medium 0 ${sticky && showingAdditionalOptions ? '0' : 'small'} 0`}>
        <Flex alignItems="center">
          <Flex.Item shouldGrow={true} shouldShrink={true} margin="0 small 0 0">
            <Heading
              as="span"
              level={sticky ? 'h2' : 'h1'}
            >
              {welcomeMessage}
            </Heading>
          </Flex.Item>
        {additionalOptions}
        </Flex>
      </View>
    )
  }

  return (
    <>
      <Flex as="section" alignItems="start">
        <Flex.Item
          shouldGrow={true}
          shouldShrink={true}
          padding="x-small medium medium medium"
          onFocus={scrollElementIntoViewIfCoveredByHeader(tabsRef)}
        >
          <K5DashboardContext.Provider
            value={{
              assignmentsDueToday,
              assignmentsMissing,
              assignmentsCompletedForToday,
              isStudent: plannerEnabled,
              responsiveSize,
              loadingOpportunities,
            }}
          >
            {currentTab && (
              <K5Tabs
                currentTab={currentTab}
                onTabChange={handleTabChange}
                tabs={availableTabs}
                tabsRef={setTabsRef}
              >
                {renderDashboardHeader}
              </K5Tabs>
            )}
            <HomeroomPage
              cards={cards}
              createPermission={createPermission}
              restrictCourseCreation={restrictCourseCreation}
              viewableAccountIds={viewableAccountIds}
              visible={currentTab === TAB_IDS.HOMEROOM}
              loadingCards={!cardsSettled}
            />
            <SchedulePage
              plannerEnabled={plannerEnabled}
              plannerInitialized={plannerInitialized}
              timeZone={timeZone}
              userHasEnrollments={!!cards?.length}
              visible={currentTab === TAB_IDS.SCHEDULE}
              singleCourse={false}
            />
            <GradesPage
              visible={currentTab === TAB_IDS.GRADES}
              currentUserRoles={currentUserRoles}
            />
            {cards && (
              <ResourcesPage
                cards={cards}
                cardsSettled={cardsSettled}
                visible={currentTab === TAB_IDS.RESOURCES}
                showStaff={true}
                isSingleCourse={false}
              />
            )}
            {currentUserRoles.includes('teacher') && (
              <TodosPage
                timeZone={timeZone}
                openTodosInNewTab={openTodosInNewTab}
                visible={currentTab === TAB_IDS.TODO}
              />
            )}
          </K5DashboardContext.Provider>
        </Flex.Item>
      </Flex>
    </>
  )
}

K5Dashboard.displayName = 'K5Dashboard'
K5Dashboard.propTypes = {
  assignmentsDueToday: PropTypes.object.isRequired,
  assignmentsMissing: PropTypes.object.isRequired,
  assignmentsCompletedForToday: PropTypes.object.isRequired,
  loadingOpportunities: PropTypes.bool.isRequired,
  createPermission: PropTypes.oneOf(['admin', 'teacher', 'student', 'no_enrollments']),
  restrictCourseCreation: PropTypes.bool.isRequired,
  viewableAccountIds: PropTypes.arrayOf(PropTypes.string),
  currentUser: PropTypes.shape({
    id: PropTypes.string,
    display_name: PropTypes.string,
    avatar_image_url: PropTypes.string,
  }).isRequired,
  currentUserRoles: PropTypes.arrayOf(PropTypes.string).isRequired,
  timeZone: PropTypes.string.isRequired,
  defaultTab: PropTypes.string,
  plannerEnabled: PropTypes.bool,
  responsiveSize: PropTypes.string,
  hideGradesTabForStudents: PropTypes.bool,
  openTodosInNewTab: PropTypes.bool.isRequired,
}
const WrappedK5Dashboard = connect(mapStateToProps)(responsiviser()(K5Dashboard))

export default props => (
  <Provider store={store}>
    <WrappedK5Dashboard {...props} />
  </Provider>
)
