import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Events.js" as Events

// The clock's calendar popup: a month grid with ISO week numbers, built to
// sit beside the weather panel — same hero-over-detail composition, same
// spacing scale, same small-caps labels.
//
// The grid is a read-out rather than a picker: today is the only marked
// day, and the only thing that moves is which month is on screen —
// chevrons, the scroll wheel, and the arrow keys all step it.
//
// BarWidget.qml owns the bar label and hands this panel the button to
// anchor against.
Panel {
  id: root
  moduleName: "io.github.rlimapro.gcal-clock"
  ipcTarget: "io.github.rlimapro.gcal-clock"
  manageIpc: false

  property var anchorItem: null

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // A small outlined text button, as in the connect state.
  component TextButton: Rectangle {
    id: textButton
    property string label: ""
    property color foreground: Commons.Color.foreground
    property string fontFamily: Style.font.family
    property bool danger: false
    signal clicked()
    readonly property color tone: danger ? Commons.Color.urgent : Commons.Color.accent
    width: buttonLabel.implicitWidth + Style.space(24)
    height: buttonLabel.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: buttonMouse.containsMouse ? Style.hoverFillFor(foreground, tone) : "transparent"
    border.width: Style.spacing.hairline
    border.color: danger ? tone : Style.normalBorderFor(foreground, tone)

    Text {
      id: buttonLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: textButton.label
      color: textButton.danger ? textButton.tone
        : (buttonMouse.containsMouse ? Style.hoverStateColor(textButton.foreground, textButton.tone) : textButton.foreground)
      font.family: textButton.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    MouseArea {
      id: buttonMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: textButton.clicked()
    }
  }

  // ---- Today. The wall clock keeps this honest across midnight so the
  //      highlight rolls over without the panel being reopened.
  property date today: new Date()
  readonly property string todayKey: Model.keyForDate(today)

  // The month on screen. Stepping moves this and nothing else: the grid is
  // a read-out, not a picker, so there is no per-day cursor to keep in sync.
  property int viewYear: today.getFullYear()
  property int viewMonth: today.getMonth()
  // A wheel notch steps one month, and a touchpad adds up its smaller deltas
  // until they make a notch's worth.
  property real wheelAccumulator: 0

  // Local noon, so a first of the month with no midnight (Havana, April 2012)
  // still names its own month; UTC would name the previous one west of Greenwich.
  readonly property date viewDate: new Date(viewYear, viewMonth, 1, 12)
  readonly property bool viewingCurrentMonth: viewYear === today.getFullYear() && viewMonth === today.getMonth()

  // Pinned to today, not to the month being browsed — stepping through the
  // calendar does not change how much of the year is gone.
  readonly property real yearDone: Model.yearProgress(today.getFullYear(), today.getMonth(), today.getDate())
  readonly property int yearDonePercent: Model.yearProgressPercent(today.getFullYear(), today.getMonth(), today.getDate())

  // Memento mori, for anyone who goes looking: double-tapping the year bar
  // asks for a birth year and a life expectancy, and a second bar tracks one
  // against the other. A birth year rather than an age, so it keeps counting
  // on its own. Without one the bar stays hidden.
  readonly property int birthYear: Model.parseBirthYear(setting("birthYear", 0), today.getFullYear())
  readonly property int age: Model.ageFromBirthYear(birthYear, today.getFullYear())
  readonly property int lifeExpectancy: Model.parseLifeExpectancy(setting("lifeExpectancy", 0))
  readonly property real lifeDone: Model.lifeProgress(age, lifeExpectancy)
  readonly property int lifeDonePercent: Model.lifeProgressPercent(age, lifeExpectancy)
  property bool editingLife: false

  // Unset falls through to the locale's own first day, so a fresh install
  // starts out matching the rest of the desktop rather than a hardcoded
  // convention. Clicking the grid's "W" heading writes the choice back to
  // shell.json.
  readonly property int weekStart: Model.normalizedWeekStart(setting("weekStartDay", null), labelLocale.firstDayOfWeek)
  // Names and the default week start follow the Omarchy language rather than
  // the system locale, which only catches up at the next login.
  readonly property var labelLocale: Qt.locale(Commons.I18n.formatLocale)
  // Qt's MMMM is the genitive form ("октября"), right beside a day but not
  // in a month heading, so the title takes the standalone name ("октябрь")
  // and lets each language order it against the year.
  readonly property string monthYearLabel: Commons.I18n.t("clock.monthYear")
    .arg(labelLocale.standaloneMonthName(viewMonth, Locale.LongFormat))
    .arg(viewDate.toLocaleDateString(labelLocale, "yyyy"))
  readonly property string nextWeekStartLabel: labelLocale.dayName(Model.toggledWeekStart(weekStart), Locale.LongFormat)
  readonly property var weekdays: Model.weekdayOrder(weekStart)
  readonly property var weeks: Model.monthGrid(viewYear, viewMonth, weekStart, todayKey)

  // ---- Google Calendar. bin/gcal-sync (run by gcal-clock.timer) writes the
  //      cache; this only reads it, and asks for a fresh sync when opened.
  property var calendarData: Events.parseCache("")
  property string selectedKey: todayKey
  readonly property var selectedEvents: Events.eventsForDay(calendarData, selectedKey)
  // Minute-fresh "now", for the now/next highlight and greying past events.
  readonly property real nowMs: clock.date.getTime()
  readonly property var spotlight: selectedKey === todayKey ? Events.nowOrNext(calendarData, nowMs) : null
  readonly property string spotlightLabel: spotlight === null ? ""
    : (spotlight.now
      ? strings.t("events.happeningNow").arg(durationLabel(Events.minutesBetween(nowMs, spotlight.event.end)))
      : strings.t("events.upNext").arg(durationLabel(Events.minutesBetween(nowMs, spotlight.event.start))))
  readonly property var dayCounts: Events.counts(selectedEvents)
  readonly property string dayHeading: {
    var date = selectedDate.toLocaleDateString(labelLocale, "dddd, d MMMM")
    if (selectedKey === todayKey) return strings.t("events.today").arg(date)
    if (selectedKey === Events.keyForMs(nowMs + 86400000)) return strings.t("events.tomorrow").arg(date)
    return date
  }
  readonly property string daySummary: {
    var parts = []
    if (dayCounts.timed > 0) parts.push(strings.tn("events.countTimed", dayCounts.timed).arg(Commons.I18n.formatNumber(dayCounts.timed)))
    if (dayCounts.allDay > 0) parts.push(strings.tn("events.countAllDay", dayCounts.allDay).arg(Commons.I18n.formatNumber(dayCounts.allDay)))
    return parts.length > 0 ? parts.join(" · ") : strings.t("events.freeDay")
  }

  readonly property int calendarWidth: Style.space(540)
  readonly property int agendaWidth: Style.space(400)
  readonly property int dividerGap: Style.space(22)
  readonly property date selectedDate: Events.dateFromKey(selectedKey)
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    id: cacheFile
    path: Quickshell.env("HOME") + "/.cache/omarchy/gcal/events.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.calendarData = Events.parseCache(text())
    onLoadFailed: root.calendarData = Events.parseCache("")
  }

  Process {
    id: syncProcess
    command: [Qt.resolvedUrl("bin/gcal-sync").toString().replace(/^file:\/\//, ""), "--no-alerts"]
  }

  function requestSync() {
    if (!syncProcess.running) syncProcess.running = true
  }

  // Not set up yet (just added from the marketplace), no account linked, or
  // Google wants a fresh sign-in: the agenda offers one clear way in.
  readonly property bool needsAccount: calendarData.errorCode === "setup"
    || calendarData.errorCode === "no-account" || calendarData.errorCode === "auth"

  Process {
    id: accountsWindow
    command: ["gnome-online-accounts-gtk"]
    onExited: forceSync.running = true
  }

  Process {
    id: forceSync
    command: [syncProcess.command[0], "--force", "--no-alerts"]
  }

  // The guided setup, in a floating terminal: it installs what is missing
  // (pacman lists the packages and asks first), opens the sign-in window,
  // waits for the account and runs the first sync.
  Process {
    id: setupTerminal
    command: ["omarchy-launch-floating-terminal-with-presentation",
      Qt.resolvedUrl("setup").toString().replace(/^file:\/\//, "")]
  }

  function connectAccount() {
    // An expired sign-in only needs the accounts window; anything else runs setup.
    if (calendarData.errorCode === "auth") {
      if (!accountsWindow.running) accountsWindow.running = true
    } else if (!setupTerminal.running) {
      setupTerminal.running = true
    }
    root.close()
  }

  // ---- Google accounts: which one the calendar shows, switch to another,
  //      unlink one (removes it from GNOME Online Accounts), or add one.
  property bool accountsOpen: false
  property var accountList: []
  property bool accountsLoaded: false
  property string pendingUnlink: ""
  readonly property bool accountBusy: accountAction.running

  Process {
    id: accountLister
    command: [syncProcess.command[0], "--list-accounts"]
    stdout: StdioCollector {
      onStreamFinished: {
        var list = []
        try { list = JSON.parse(this.text) } catch (e) {}
        root.accountList = Array.isArray(list) ? list.slice(0, 20) : []
        root.accountsLoaded = true
      }
    }
  }

  Process {
    id: accountAction
    onExited: root.listAccounts()
  }

  Process {
    id: addAccountWindow
    command: ["gnome-online-accounts-gtk"]
    onExited: root.listAccounts()
  }

  function listAccounts() {
    if (!accountLister.running) accountLister.running = true
  }

  function toggleAccounts() {
    root.accountsOpen = !root.accountsOpen
    root.pendingUnlink = ""
    if (root.accountsOpen) root.listAccounts()
  }

  function runAccountAction(flag, id) {
    if (accountAction.running) return
    accountAction.command = [syncProcess.command[0], flag, id]
    accountAction.running = true
  }

  function useAccount(account) {
    if (account.current || !account.calendar) return
    root.pendingUnlink = ""
    root.runAccountAction("--use-account", account.id)
  }

  // Two clicks: the first arms the button, the second unlinks.
  function unlinkAccount(account) {
    if (root.pendingUnlink !== account.id) {
      root.pendingUnlink = account.id
      return
    }
    root.pendingUnlink = ""
    root.runAccountAction("--remove-account", account.id)
  }

  function addAccount() {
    if (!addAccountWindow.running) addAccountWindow.running = true
  }

  function selectDay(key) {
    root.selectedKey = key
  }

  function timeLabel(ms) {
    return new Date(ms).toLocaleTimeString(root.labelLocale, Locale.ShortFormat)
  }

  // An event that began on an earlier day shows "…" where its start would be.
  function startLabel(ev) {
    return Events.keyForMs(ev.start) === root.selectedKey ? timeLabel(ev.start) : "…"
  }

  function durationLabel(minutes) {
    var m = Math.max(0, Math.round(minutes))
    if (m < 60) return strings.t("events.minutes").arg(Commons.I18n.formatNumber(m))
    var h = Math.floor(m / 60), rest = m % 60
    if (h >= 24 && rest === 0 && h % 24 === 0) return strings.tn("events.days", h / 24).arg(Commons.I18n.formatNumber(h / 24))
    return rest === 0
      ? strings.t("events.hours").arg(Commons.I18n.formatNumber(h))
      : strings.t("events.hoursMinutes").arg(Commons.I18n.formatNumber(h)).arg(Commons.I18n.formatNumber(rest))
  }

  function titleOf(ev) {
    return ev.title !== "" ? ev.title : strings.t("events.untitled")
  }

  // Where it happens and who is in it: "Google Meet · 35 guests".
  function eventMeta(ev) {
    var parts = []
    if (ev.location !== "") parts.push(ev.location)
    if (ev.meet !== "" && ev.meetName !== "" && ev.location.indexOf(ev.meetName) === -1) parts.push(ev.meetName)
    if (ev.attendees > 1) parts.push(strings.tn("events.guests", ev.attendees).arg(Commons.I18n.formatNumber(ev.attendees)))
    if (parts.length === 0 && ev.calendar !== "") parts.push(ev.calendar)
    return parts.join(" · ")
  }

  function spotlightMeta(ev) {
    var range = timeLabel(ev.start) + " – " + timeLabel(ev.end)
    var meta = eventMeta(ev)
    return meta !== "" ? range + " · " + meta : range
  }

  // Only links that pass Events.js's allowlists reach here; checked once more
  // so nothing else is ever handed to the desktop's URL opener.
  function openUrl(link) {
    var safe = Events.safeLink(link)
    if (safe === "") return
    Qt.openUrlExternally(safe)
    root.close()
  }


  // Guarded so the widget renders before the bar is injected (the bar-widget
  // contract instantiates it bare).
  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int cellWidth: Style.space(52)
  readonly property int cellHeight: Style.space(34)
  readonly property int cellSpacing: Style.space(2)
  readonly property int weekColumnWidth: Style.space(32)
  readonly property int gutterWidth: Style.space(14)

  function open() {
    refresh()
    root.controller.show()
  }

  function close() {
    // Dismissing the panel mid-edit would otherwise leave the inputs up,
    // waiting behind a closed popup for the next time it opens.
    if (root.editingLife) root.cancelEditingLife()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function refresh() {
    root.accountsOpen = false
    root.pendingUnlink = ""
    root.today = new Date()
    root.goToToday()
    root.requestSync()
  }

  // The same catch-up for the calendar's own clock, which is how today moves
  // after a sleep that crossed midnight. Its onDateChanged keeps a browsed
  // month, where refresh() would send it back to today.
  function resync() {
    clock.resync()
  }

  function goToToday() {
    root.viewYear = today.getFullYear()
    root.viewMonth = today.getMonth()
    root.selectedKey = root.todayKey
  }

  function moveMonth(delta) {
    var next = Model.stepMonth(viewYear, viewMonth, delta)
    root.viewYear = next.year
    root.viewMonth = next.month
  }

  function moveYear(delta) {
    moveMonth(delta * 12)
  }

  // Applied locally first so the panel redraws on the click itself; the
  // shell.json write comes back through the bar as the same value. With no
  // writable entry (the widget is not in the layout) it stays a session-only
  // preference rather than doing nothing. The host widget builds its own
  // entry when the label format is cycled, so it has to be kept in step or
  // it would write this key straight back out from a stale copy.
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]

    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function setWeekStart(day) {
    var next = Model.normalizedWeekStart(day, root.weekStart)
    if (next === root.weekStart) return
    persistSettings({ weekStartDay: Model.weekStartSettingName(next) })
  }

  function startEditingLife() {
    root.editingLife = true
    Qt.callLater(function() {
      var content = panel.loadedContent
      if (!content) return
      var bornField = content.bornField
      var expectancyField = content.expectancyField
      bornField.text = root.birthYear > 0 ? String(root.birthYear) : ""
      expectancyField.text = String(root.lifeExpectancy)
      bornField.selectAll()
      bornField.forceActiveFocus()
    })
  }

  function cancelEditingLife() {
    root.editingLife = false
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  // Shared by both fields: Tab hops to the other one, Enter commits the pair,
  // Escape drops the lot.
  function handleLifeKey(event, other) {
    if (event.key === Qt.Key_Escape) {
      root.cancelEditingLife()
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.commitLife()
      event.accepted = true
    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      other.selectAll()
      other.forceActiveFocus()
      event.accepted = true
    }
  }

  // Double-tapping the life bar puts it away again. The expectancy stays in
  // the config so setting a birth year again brings your own number back
  // rather than the default.
  function clearLife() {
    if (root.birthYear <= 0) return
    persistSettings({ birthYear: 0 })
  }

  function commitLife() {
    var content = panel.loadedContent
    if (!content) return
    var bornField = content.bornField
    var expectancyField = content.expectancyField
    var born = Model.parseBirthYear(bornField.text, today.getFullYear())
    var span = Model.parseLifeExpectancy(expectancyField.text)
    if (born !== root.birthYear || span !== root.lifeExpectancy)
      persistSettings({ birthYear: born, lifeExpectancy: span })
    cancelEditingLife()
  }

  function toggleWeekStart() {
    setWeekStart(Model.toggledWeekStart(root.weekStart))
  }

  // English short day names, matching the rest of the interface.
  function weekdayLabel(weekday) {
    return String(labelLocale.dayName(weekday, Locale.ShortFormat)).toUpperCase()
  }

  WallClock {
    id: clock
    onDateChanged: {
      if (Model.keyForDate(clock.date) === String(root.todayKey)) return
      var followToday = root.viewingCurrentMonth
      root.today = clock.date
      if (followToday) root.goToToday()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    // Anchor under the widget rather than the middle of the bar, so the
    // popup follows wherever the widget is placed.
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(root.calendarWidth + root.dividerGap * 2 + Style.spacing.hairline + root.agendaWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias bornField: bornField
      property alias expectancyField: expectancyField
      implicitHeight: calendarColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editingLife
      onMoveRequested: function(dx, dy) {
        if (dx !== 0) root.moveMonth(dx)
        if (dy !== 0) root.moveYear(dy)
      }
      onActivateRequested: root.goToToday()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "[") root.moveMonth(-1)
        else if (t === "]") root.moveMonth(1)
        else if (t === "{") root.moveYear(-1)
        else if (t === "}") root.moveYear(1)
        else if (t === "t" || t === "T") root.goToToday()
        else if (t === "w" || t === "W") root.toggleWeekStart()
      }

      Flickable {
        id: calendarScroll
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: root.calendarWidth
        contentWidth: calendarColumn.width
        contentHeight: calendarColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height || contentWidth > width

        Column {
          id: calendarColumn
          // Never narrower than the grid. The popup width is capped to what
          // the screen allows, and a fixed seven-column grid would otherwise
          // lose its last days off the edge instead of scrolling.
          width: Math.max(calendarScroll.width, gridColumn.width)
          spacing: Style.space(8)

          // ---- Hero: today, centered. Once the view has stepped back
          //      it is also the way home — clicking the date you are
          //      looking for beats hunting for a reset button.
          Item {
            width: parent.width
            height: heroRow.height

            Row {
              id: heroRow
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(22)

              Text {
                // Baseline-aligned, not center-aligned: "July 26" carries a
                // descender, so centering the two boxes leaves the icon
                // sitting visibly low against the digits.
                anchors.baseline: heroDate.baseline
                text: "󰃭"
                color: heroMouse.containsMouse
                  ? Style.hoverStateColor(root.contentForeground, Commons.Color.accent)
                  : root.contentForeground
                font.family: root.contentFontFamily
                // Decorative, and deliberately outside the Style.font.*
                // scale. Sized so the glyph reads at the cap height of the
                // date beside it rather than towering over it.
                font.pixelSize: 48
              }

              Text {
                id: heroDate
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                text: root.today.toLocaleDateString(root.labelLocale, Commons.I18n.t("clock.dayMonthFormat"))
                color: heroMouse.containsMouse
                  ? Style.hoverStateColor(root.contentForeground, Commons.Color.accent)
                  : root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: 52
                font.bold: true
              }
            }

            MouseArea {
              id: heroMouse
              x: heroRow.x
              y: heroRow.y
              width: heroRow.width
              height: heroRow.height
              enabled: !root.viewingCurrentMonth
              hoverEnabled: enabled
              cursorShape: Qt.PointingHandCursor
              onClicked: root.goToToday()

              PanelToolTip {
                visible: heroMouse.containsMouse
                text: Commons.I18n.t("clock.backToToday")
                fontFamily: root.contentFontFamily
              }
            }
          }

          // ---- Year progress, doubling as the rule under the hero:
          //      a plain hairline said nothing, and whole days done
          //      over days in the year says the same thing louder.
          Item {
            width: parent.width
            height: yearBlock.y + yearBlock.height

            Item {
              id: yearBlock
              y: Style.space(6)
              anchors.horizontalCenter: parent.horizontalCenter
              width: gridColumn.width
              height: Math.max(yearLabel.implicitHeight, Style.space(10))

              TapHandler {
                enabled: !root.editingLife
                onDoubleTapped: root.startEditingLife()
              }

              Row {
                visible: root.editingLife
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(10)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: Commons.I18n.t("clock.born")
                  textFormat: Text.PlainText
                  color: Qt.darker(root.contentForeground, 1.5)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.letterSpacing: 1
                }

                TextField {
                  id: bornField
                  width: Style.space(70)
                  anchors.verticalCenter: parent.verticalCenter
                  placeholderText: Commons.I18n.t("clock.year")
                  foreground: root.contentForeground
                  font.family: root.contentFontFamily
                  inputMethodHints: Qt.ImhDigitsOnly

                  Keys.onPressed: function(event) { root.handleLifeKey(event, expectancyField) }
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.verticalCenterOffset: 0
                  leftPadding: Style.space(6)
                  text: Commons.I18n.t("clock.liveTo")
                  textFormat: Text.PlainText
                  color: Qt.darker(root.contentForeground, 1.5)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.letterSpacing: 1
                }

                TextField {
                  id: expectancyField
                  width: Style.space(60)
                  anchors.verticalCenter: parent.verticalCenter
                  placeholderText: "90"
                  foreground: root.contentForeground
                  font.family: root.contentFontFamily
                  inputMethodHints: Qt.ImhDigitsOnly

                  Keys.onPressed: function(event) { root.handleLifeKey(event, bornField) }
                }
              }

              Text {
                id: yearLabel
                textFormat: Text.PlainText
                visible: !root.editingLife
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: Commons.I18n.formatNumber(root.today.getFullYear())
                color: Qt.darker(root.contentForeground, 1.5)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }

              Text {
                id: yearPercent
                textFormat: Text.PlainText
                visible: !root.editingLife
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Commons.I18n.formatNumber(root.yearDonePercent) + "%"
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Rectangle {
                id: yearTrack
                visible: !root.editingLife
                anchors.left: yearLabel.right
                anchors.right: yearPercent.left
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(6)
                radius: Style.cornerRadius > 0 ? height / 2 : 0
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)

                Rectangle {
                  width: Math.round(parent.width * root.yearDone)
                  height: parent.height
                  radius: parent.radius
                  color: Style.selectedStateColor(root.contentForeground, Commons.Color.accent)

                  Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
                }
              }
            }
          }

          // ---- Memento mori. Only here once someone has gone looking and
          //      given an age; the same rail as the year above it, measured
          //      against a nominal lifetime.
          Item {
            visible: root.birthYear > 0
            width: parent.width
            height: visible ? lifeBlock.height : 0

            Item {
              id: lifeBlock
              anchors.horizontalCenter: parent.horizontalCenter
              width: gridColumn.width
              height: Math.max(lifeLabel.implicitHeight, Style.space(10))

              Text {
                id: lifeLabel
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: Commons.I18n.t("clock.life")
                textFormat: Text.PlainText
                color: Qt.darker(root.contentForeground, 1.5)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }

              Text {
                id: lifePercent
                textFormat: Text.PlainText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Commons.I18n.formatNumber(root.lifeDonePercent) + "%"
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Rectangle {
                anchors.left: lifeLabel.right
                anchors.right: lifePercent.left
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(6)
                radius: Style.cornerRadius > 0 ? height / 2 : 0
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)

                Rectangle {
                  width: Math.round(parent.width * root.lifeDone)
                  height: parent.height
                  radius: parent.radius
                  color: Style.selectedStateColor(root.contentForeground, Commons.Color.accent)

                  Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
                }
              }

              TapHandler {
                onDoubleTapped: root.clearLife()
              }

              MouseArea {
                id: lifeMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton

                PanelToolTip {
                  visible: lifeMouse.containsMouse
                  text: "Memento Mori"
                  fontFamily: root.contentFontFamily
                }
              }
            }
          }

          // ---- Month grid: week numbers down a gutter on the left, then
          //      the seven day columns. Always six rows, so the popup is
          //      exactly as tall in February as it is in August.
          Item {
            width: parent.width
            height: gridColumn.y + gridColumn.height

            WheelHandler {
              onWheel: function(event) {
                var wheel = Util.wheelSteps(root.wheelAccumulator, event.angleDelta.y)
                root.wheelAccumulator = wheel.remainder
                if (wheel.steps !== 0) root.moveMonth(-wheel.steps)
              }
            }

            Column {
              id: gridColumn
              // The meter above is a solid rule; the grid needs room to
              // read as its own block rather than hanging off it.
              y: Style.space(18)
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(3)

              Row {
                id: headerRow
                spacing: root.cellSpacing

                // The week-number heading doubles as the week-start toggle.
                // It is the one control in the panel whose meaning is not
                // self-evident, so it carries a tooltip naming the day the
                // click will switch to.
                Rectangle {
                  width: root.weekColumnWidth
                  height: Style.space(16)
                  radius: Style.cornerRadius
                  color: weekStartMouse.containsMouse
                    ? Style.hoverFillFor(root.contentForeground, Commons.Color.accent)
                    : "transparent"

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Commons.I18n.t("clock.weekShort")
                    color: weekStartMouse.containsMouse
                      ? Style.hoverStateColor(root.contentForeground, Commons.Color.accent)
                      : Qt.darker(root.contentForeground, 1.9)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 1
                    font.bold: true
                  }

                  MouseArea {
                    id: weekStartMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleWeekStart()
                  }

                  PanelToolTip {
                    visible: weekStartMouse.containsMouse
                    text: Commons.I18n.t("clock.startWeeksOn").arg(root.nextWeekStartLabel)
                    fontFamily: root.contentFontFamily
                  }
                }

                Item {
                  width: root.gutterWidth
                  height: Style.space(16)
                }

                Repeater {
                  model: root.weekdays

                  Text {
                    textFormat: Text.PlainText
                    required property var modelData
                    width: root.cellWidth
                    height: Style.space(16)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.weekdayLabel(modelData)
                    color: Qt.darker(root.contentForeground, 1.5)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 1
                    font.bold: true
                  }
                }
              }

              Repeater {
                model: root.weeks

                Row {
                  required property var modelData
                  spacing: root.cellSpacing

                  Text {
                    textFormat: Text.PlainText
                    width: root.weekColumnWidth
                    height: root.cellHeight
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Commons.I18n.formatNumber(modelData.week)
                    color: Qt.darker(root.contentForeground, 1.9)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Item {
                    width: root.gutterWidth
                    height: root.cellHeight
                  }

                  Repeater {
                    model: modelData.days

                    Rectangle {
                      id: dayCell
                      required property var modelData
                      readonly property var dots: Events.dotColors(root.calendarData, modelData.key, 3)
                      readonly property bool selected: modelData.key === root.selectedKey

                      width: root.cellWidth
                      height: root.cellHeight
                      radius: Style.cornerRadius
                      // Today is outlined, not filled: a lit-up block shouts
                      // over a grid this quiet. The selected day gets the
                      // hover fill, so it reads as picked without shouting.
                      color: dayCell.selected || dayMouse.containsMouse
                        ? Style.hoverFillFor(root.contentForeground, Commons.Color.accent)
                        : "transparent"
                      border.width: modelData.today ? Style.spacing.hairline : 0
                      border.color: Style.normalBorderFor(root.contentForeground, Commons.Color.accent)

                      Text {
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: dayCell.dots.length > 0 ? -Style.space(3) : 0
                        text: Commons.I18n.formatNumber(modelData.day)
                        color: modelData.inMonth
                          ? (modelData.weekend ? Qt.darker(root.contentForeground, 1.45) : root.contentForeground)
                          : Qt.darker(root.contentForeground, 2.2)
                        font.family: root.contentFontFamily
                        font.pixelSize: Style.font.body
                        font.bold: modelData.today || dayCell.dots.length > 0
                      }

                      // One dot per calendar with events that day, in the
                      // calendar's Google color.
                      Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Style.space(4)
                        spacing: Style.space(3)
                        opacity: modelData.inMonth ? 1 : 0.45

                        Repeater {
                          model: dayCell.dots

                          Rectangle {
                            required property var modelData
                            width: Style.space(5)
                            height: width
                            radius: width / 2
                            color: modelData !== "" ? modelData : Commons.Color.accent
                          }
                        }
                      }

                      MouseArea {
                        id: dayMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectDay(modelData.key)
                      }
                    }
                  }
                }
              }
            }

            // Hairline down the week-number gutter, drawn only beside the
            // day rows so it does not cut through the header band. Placed
            // by x, so it follows the rows to the right edge when mirrored.
            Rectangle {
              readonly property real gutterOffset: root.weekColumnWidth + root.cellSpacing + Math.round((root.gutterWidth - width) / 2)
              x: LayoutMirroring.enabled
                ? gridColumn.x + gridColumn.width - gutterOffset - width
                : gridColumn.x + gutterOffset
              y: gridColumn.y + headerRow.height + gridColumn.spacing
              width: Style.spacing.hairline
              height: gridColumn.height - headerRow.height - gridColumn.spacing
              color: root.contentForeground
              opacity: 0.1
            }
          }

          // ---- Month stepping, spanning the grid it drives. The chevrons
          //      sit on the grid's outer bounds, the same edges the year
          //      rail above uses, so the row reads as the panel's other
          //      full-width rail instead of a cluster floating in space.
          //      The label is centered and fixed-width, so it holds still
          //      from "MAY" to "SEPTEMBER".
          Item {
            width: parent.width
            height: monthNav.height

            Item {
              id: monthNav
              anchors.horizontalCenter: parent.horizontalCenter
              width: gridColumn.width
              height: monthLabel.implicitHeight + Style.space(10)

              Text {
                id: monthLabel
                textFormat: Text.PlainText
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                // Fixed width so the chevrons hold still between a
                // "MAY 2026" and a "SEPTEMBER 2026".
                width: Style.space(130)
                horizontalAlignment: Text.AlignHCenter
                text: root.monthYearLabel.toUpperCase()
                color: Qt.darker(root.contentForeground, 1.4)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.body
                font.letterSpacing: 1
              }

              PanelActionButton {
                // Pulled out by the button's own padding so the glyph, not
                // its hit box, lines up with the "2026" on the year rail.
                anchors.left: parent.left
                anchors.leftMargin: -Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                // Previous points back along the reading direction.
                iconText: Commons.I18n.rightToLeft ? "󰅂" : "󰅁"
                tooltipText: Commons.I18n.t("clock.previousMonth")
                foreground: root.contentForeground
                fontFamily: root.contentFontFamily
                onClicked: root.moveMonth(-1)
              }

              PanelActionButton {
                anchors.right: parent.right
                anchors.rightMargin: -Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                iconText: Commons.I18n.rightToLeft ? "󰅁" : "󰅂"
                tooltipText: Commons.I18n.t("clock.nextMonth")
                foreground: root.contentForeground
                fontFamily: root.contentFontFamily
                onClicked: root.moveMonth(1)
              }
            }
          }
        }
      }

      // Hairline between the calendar and the agenda, the same weight as the
      // week-number gutter inside the grid.
      Rectangle {
        id: agendaDivider
        anchors.left: calendarScroll.right
        anchors.leftMargin: root.dividerGap
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: Style.space(4)
        anchors.bottomMargin: Style.space(4)
        width: Style.spacing.hairline
        color: root.contentForeground
        opacity: 0.1
      }

      // ---- Agenda: the selected day's events beside the month. As tall as
      //      the calendar; a long day scrolls inside it.
      Item {
        id: agendaPane
        anchors.left: agendaDivider.right
        anchors.leftMargin: root.dividerGap
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom

        // Day heading: "TODAY · THURSDAY, DECEMBER 17", then what it holds.
        Column {
          id: agendaHeader
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.topMargin: Style.space(4)
          spacing: Style.space(4)

          Item {
            width: parent.width
            height: dayTitle.implicitHeight

            Text {
              id: dayTitle
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: openDayButton.left
              anchors.rightMargin: Style.space(8)
              elide: Text.ElideRight
              text: root.dayHeading.toUpperCase()
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.body
              font.letterSpacing: 1
              font.bold: true
            }

            PanelActionButton {
              id: openDayButton
              anchors.right: parent.right
              anchors.rightMargin: -Style.space(8)
              anchors.verticalCenter: dayTitle.verticalCenter
              iconText: "󰏌"
              tooltipText: strings.t("events.openDay")
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.openUrl(Events.dayUrl(root.selectedKey))
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            elide: Text.ElideRight
            text: root.daySummary
            color: Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.5
          }
        }

        // ---- Not connected: one clear way in, instead of an empty list.
        Column {
          id: connectState
          visible: root.needsAccount && !root.accountsOpen
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "󰃭"
            color: Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: 40
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.calendarData.errorCode === "auth" ? strings.t("connect.expiredTitle") : strings.t("connect.title")
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("connect.body")
            color: Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Item { width: 1; height: Style.space(4) }

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: connectLabel.implicitWidth + Style.space(32)
            height: connectLabel.implicitHeight + Style.space(16)
            radius: Style.cornerRadius
            color: connectMouse.containsMouse
              ? Style.hoverFillFor(root.contentForeground, Commons.Color.accent)
              : "transparent"
            border.width: Style.spacing.hairline
            border.color: Style.normalBorderFor(root.contentForeground, Commons.Color.accent)

            Text {
              id: connectLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: (root.calendarData.errorCode === "auth" ? strings.t("connect.signInAgain") : strings.t("connect.button"))
              color: connectMouse.containsMouse
                ? Style.hoverStateColor(root.contentForeground, Commons.Color.accent)
                : root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.body
            }

            MouseArea {
              id: connectMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.connectAccount()
            }
          }
        }

        Flickable {
          id: agendaScroll
          visible: !root.needsAccount && !root.accountsOpen
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: agendaHeader.bottom
          anchors.topMargin: Style.space(14)
          anchors.bottom: agendaFooter.top
          anchors.bottomMargin: Style.space(8)
          contentWidth: width
          contentHeight: agendaList.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height

          Column {
            id: agendaList
            width: agendaScroll.width
            spacing: 0

            // ---- Now / next: the one event worth a glance, set apart by a
            //      faint fill and its calendar's color down the edge.
            Rectangle {
              id: spotlight
              readonly property var info: root.spotlight
              visible: info !== null
              width: parent.width
              height: visible ? spotlightBody.implicitHeight + Style.space(24) : 0
              radius: Style.cornerRadius
              color: spotlightMouse.containsMouse
                ? Style.hoverFillFor(root.contentForeground, Commons.Color.accent)
                : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)

              Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: Style.space(10)
                width: Style.space(3)
                radius: Style.cornerRadius > 0 ? width / 2 : 0
                color: spotlight.info && spotlight.info.event.color !== "" ? spotlight.info.event.color : Commons.Color.accent
              }

              MouseArea {
                id: spotlightMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: spotlight.info && spotlight.info.event.link !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (spotlight.info) root.openUrl(spotlight.info.event.link)
              }

              Column {
                id: spotlightBody
                anchors.left: parent.left
                anchors.leftMargin: Style.space(24)
                anchors.right: spotlightJoin.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(3)

                Text {
                  textFormat: Text.PlainText
                  text: root.spotlightLabel.toUpperCase()
                  color: Commons.Color.accent
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1
                  font.bold: true
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  elide: Text.ElideRight
                  text: spotlight.info ? root.titleOf(spotlight.info.event) : ""
                  color: root.contentForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.subtitle
                  font.bold: true
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  elide: Text.ElideRight
                  text: spotlight.info ? root.spotlightMeta(spotlight.info.event) : ""
                  color: Qt.darker(root.contentForeground, 1.5)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                }
              }

              PanelActionButton {
                id: spotlightJoin
                visible: spotlight.info !== null && spotlight.info.event.meet !== ""
                anchors.right: parent.right
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰕧"
                fontSize: Math.round(Style.font.icon * 1.4)
                hoverColor: Commons.Color.accent
                tooltipText: spotlight.info ? strings.t("events.join").arg(spotlight.info.event.meetName || "Meet") : ""
                foreground: Commons.Color.accent
                fontFamily: root.contentFontFamily
                onClicked: if (spotlight.info) root.openUrl(spotlight.info.event.meet)
              }
            }

            Item { width: 1; height: spotlight.visible ? Style.space(14) : 0 }

            Text {
              visible: root.selectedEvents.length === 0
              topPadding: Style.space(6)
              textFormat: Text.PlainText
              text: strings.t("events.none")
              color: Qt.darker(root.contentForeground, 1.9)
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.body
            }

            Repeater {
              model: root.selectedEvents

              Item {
                id: eventRow
                required property var modelData
                required property int index
                readonly property bool firstOfSection: index === 0 || root.selectedEvents[index - 1].allDay !== modelData.allDay
                readonly property bool over: Events.isOver(modelData, root.nowMs)

                width: agendaList.width
                height: sectionLabel.height + rowBody.height

                // "ALL DAY" / "SCHEDULED" above the first row of each kind.
                Text {
                  id: sectionLabel
                  visible: eventRow.firstOfSection
                  height: visible ? implicitHeight + Style.space(4) : 0
                  topPadding: visible && eventRow.index > 0 ? Style.space(10) : 0
                  textFormat: Text.PlainText
                  text: (eventRow.modelData.allDay ? strings.t("events.allDaySection") : strings.t("events.scheduled")).toUpperCase()
                  color: Qt.darker(root.contentForeground, 1.9)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1
                  font.bold: true
                }

                Item {
                  id: rowBody
                  anchors.top: sectionLabel.bottom
                  width: parent.width
                  height: details.implicitHeight + Style.space(20)
                  opacity: eventRow.over ? 0.45 : 1

                  // The clear line between events: a hairline over every
                  // row but the first of its section.
                  Rectangle {
                    visible: !eventRow.firstOfSection
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: Style.spacing.hairline
                    color: root.contentForeground
                    opacity: 0.1
                  }

                  Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: Style.spacing.hairline
                    radius: Style.cornerRadius
                    color: rowMouse.containsMouse && eventRow.modelData.link !== ""
                      ? Style.hoverFillFor(root.contentForeground, Commons.Color.accent)
                      : "transparent"
                  }

                  MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: eventRow.modelData.link !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.openUrl(eventRow.modelData.link)
                  }

                  // Time column: start over duration, or "All day".
                  Column {
                    id: timeColumn
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(4)
                    anchors.top: parent.top
                    anchors.topMargin: Style.space(10)
                    width: Style.space(62)
                    spacing: Style.space(2)

                    Text {
                      textFormat: Text.PlainText
                      width: parent.width
                      elide: Text.ElideRight
                      text: eventRow.modelData.allDay ? "—" : root.startLabel(eventRow.modelData)
                      color: root.contentForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.body
                      font.bold: !eventRow.modelData.allDay
                    }

                    Text {
                      visible: !eventRow.modelData.allDay
                      textFormat: Text.PlainText
                      width: parent.width
                      elide: Text.ElideRight
                      text: root.durationLabel(Events.minutesBetween(eventRow.modelData.start, eventRow.modelData.end))
                      color: Qt.darker(root.contentForeground, 1.9)
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  Rectangle {
                    id: colorBar
                    anchors.left: timeColumn.right
                    anchors.leftMargin: Style.space(8)
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: Style.space(12)
                    anchors.bottomMargin: Style.space(12)
                    width: Style.space(3)
                    radius: Style.cornerRadius > 0 ? width / 2 : 0
                    color: eventRow.modelData.color !== "" ? eventRow.modelData.color : Commons.Color.accent
                  }

                  Column {
                    id: details
                    anchors.left: colorBar.right
                    anchors.leftMargin: Style.space(12)
                    anchors.right: joinButton.visible ? joinButton.left : parent.right
                    anchors.rightMargin: Style.space(6)
                    anchors.top: parent.top
                    anchors.topMargin: Style.space(10)
                    spacing: Style.space(3)

                    Text {
                      textFormat: Text.PlainText
                      width: parent.width
                      elide: Text.ElideRight
                      text: root.titleOf(eventRow.modelData)
                      color: root.contentForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.body
                      font.strikeout: false
                    }

                    Text {
                      readonly property string meta: root.eventMeta(eventRow.modelData)
                      visible: meta !== ""
                      textFormat: Text.PlainText
                      width: parent.width
                      elide: Text.ElideRight
                      text: meta
                      color: Qt.darker(root.contentForeground, 1.6)
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                    }

                    Text {
                      visible: eventRow.modelData.organizer !== ""
                      textFormat: Text.PlainText
                      width: parent.width
                      elide: Text.ElideRight
                      text: strings.t("events.organizer").arg(eventRow.modelData.organizer)
                      color: Qt.darker(root.contentForeground, 2.0)
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  // Minimal join: just the camera glyph, lit on hover.
                  PanelActionButton {
                    id: joinButton
                    visible: eventRow.modelData.meet !== "" && !eventRow.over
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    iconText: "󰕧"
                fontSize: Math.round(Style.font.icon * 1.4)
                hoverColor: Commons.Color.accent
                    tooltipText: strings.t("events.join").arg(eventRow.modelData.meetName || "Meet")
                    foreground: Qt.darker(root.contentForeground, 1.3)
                    fontFamily: root.contentFontFamily
                    onClicked: root.openUrl(eventRow.modelData.meet)
                  }
                }
              }
            }
          }
        }

        // ---- Accounts view, in place of the agenda.
        Column {
          id: accountsView
          visible: root.accountsOpen
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: agendaHeader.bottom
          anchors.topMargin: Style.space(14)
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: strings.t("accounts.title").toUpperCase()
            color: Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1
            font.bold: true
          }

          Repeater {
            model: root.accountList

            delegate: Rectangle {
              id: accountRow
              required property var modelData
              readonly property bool usable: !modelData.current && modelData.calendar && !root.accountBusy
              width: accountsView.width
              height: accountText.implicitHeight + Style.space(16)
              radius: Style.cornerRadius
              color: accountMouse.containsMouse && usable
                ? Style.hoverFillFor(root.contentForeground, Commons.Color.accent) : "transparent"
              border.width: modelData.current ? Style.spacing.hairline : 0
              border.color: Commons.Color.accent

              MouseArea {
                id: accountMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: accountRow.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.useAccount(accountRow.modelData)
              }

              Text {
                id: accountCheck
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(18)
                textFormat: Text.PlainText
                text: accountRow.modelData.current ? "󰄬" : ""
                color: Commons.Color.accent
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.body
              }

              Column {
                id: accountText
                anchors.left: accountCheck.right
                anchors.right: unlinkButton.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  width: parent.width
                  elide: Text.ElideMiddle
                  textFormat: Text.PlainText
                  text: accountRow.modelData.email
                  color: root.contentForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.body
                }

                Text {
                  width: parent.width
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: accountRow.modelData.current ? strings.t("accounts.showing")
                    : (accountRow.modelData.calendar ? strings.t("accounts.choose") : strings.t("accounts.calendarOff"))
                  color: Qt.darker(root.contentForeground, 1.6)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              TextButton {
                id: unlinkButton
                anchors.right: parent.right
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                enabled: !root.accountBusy
                opacity: enabled ? 1 : 0.5
                danger: root.pendingUnlink === accountRow.modelData.id
                label: danger ? strings.t("accounts.confirmUnlink") : strings.t("accounts.unlink")
                foreground: root.contentForeground
                fontFamily: root.contentFontFamily
                onClicked: root.unlinkAccount(accountRow.modelData)
              }
            }
          }

          Text {
            visible: root.accountsLoaded && root.accountList.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("accounts.none")
            color: Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Item { width: 1; height: Style.space(6) }

          Row {
            spacing: Style.space(8)

            TextButton {
              label: strings.t("accounts.add")
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.addAccount()
            }

            TextButton {
              label: strings.t("accounts.back")
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.toggleAccounts()
            }
          }

          Text {
            visible: root.accountBusy
            textFormat: Text.PlainText
            text: strings.t("accounts.working")
            color: Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }
        }

        // Sync status, quietly, at the foot of the column, and the account
        // it comes from: click it to switch, add or unlink accounts.
        Item {
          id: agendaFooter
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(2)
          height: Math.max(syncStatus.implicitHeight, accountLink.implicitHeight)
          visible: root.calendarData.errorCode !== "setup"

          Text {
            id: syncStatus
            anchors.left: parent.left
            anchors.right: accountLink.left
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            visible: !root.needsAccount
            text: root.calendarData.error !== ""
              ? strings.t("events.offline")
              : (root.calendarData.updated > 0
                ? strings.t("events.updated").arg(root.timeLabel(root.calendarData.updated))
                : strings.t("events.waiting"))
            color: root.calendarData.error !== "" ? Commons.Color.urgent : Qt.darker(root.contentForeground, 2.0)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            id: accountLink
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width * 0.6)
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            text: "󰀉  " + (root.calendarData.account !== "" ? root.calendarData.account : strings.t("accounts.title"))
            color: accountLinkMouse.containsMouse || root.accountsOpen
              ? Commons.Color.accent : Qt.darker(root.contentForeground, 1.6)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption

            MouseArea {
              id: accountLinkMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleAccounts()
            }
          }
        }
      }
    }
  }
}
