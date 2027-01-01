import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Dialogs as Dialogs
import QtCore
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import "storage.js" as Storage

PlasmoidItem {
    id: root

    width: Kirigami.Units.gridUnit * 25
    height: Kirigami.Units.gridUnit * 35

    preferredRepresentation: compactRepresentation

    property var todos: []
    property var taskTimers: ({})
    property double clockNow: Date.now()
    signal editTaskTime(int taskId, string title)
    signal resetTaskTime(int taskId)

    function timerInfo(task) {
        if (!task) return {minutes:0,remaining:0,running:false,elapsed:0,fraction:0}
        var minutes = Storage.estimateMinutes(task.title)
        var rec = taskTimers[task.id]
        var elapsed = Storage.timerElapsed(rec,clockNow)
        var remaining = minutes * 60000 - elapsed
        var running = !!rec && rec.started_at !== null && rec.started_at !== undefined && !task.completed
        return {minutes:minutes, remaining:remaining, running:running,
                elapsed:elapsed, fraction:minutes > 0 ? Math.max(0,Math.min(1,remaining/(minutes*60000))) : 0}
    }

    function formatDuration(milliseconds) {
        var seconds = Math.floor(Math.abs(milliseconds)/1000)
        var hours = Math.floor(seconds/3600)
        var mins = Math.floor(seconds/60)%60
        var secs = seconds%60
        return (milliseconds < 0 ? "+" : "") + (hours ? hours+"h "+mins+"m" :
            mins+":"+(secs<10?"0":"")+secs)
    }

    function timeColor(fraction) {
        return fraction > 0.5 ? "#78c69a" : fraction > 0.2 ? "#e7b85c" : "#ef7777"
    }

    function toggleTimer(id) {
        try { Storage.toggleTaskTimer(id); loadTodos(); checkTimerAlarms() }
        catch (e) { showNotice(String(e)) }
    }

    function removeTaskTime(id) {
        try { Storage.removeTaskTimer(id); loadTodos(); showNotice("Timer removed.") }
        catch (e) { showNotice(String(e)) }
    }

    function checkTimerAlarms() {
        for (var i = 0; i < todos.length; i++) {
            var t = todos[i]
            var rec = taskTimers[t.id]
            if (!rec || rec.started_at === null || rec.started_at === undefined || t.completed) continue
            var info = timerInfo(t)
            if (!info.minutes || info.remaining > 0 || rec.alarm_budget_ms === info.minutes*60000) continue
            try {
                var alarm = Storage.claimTimerAlarm(t.id)
                if (alarm) {
                    loadTodos()
                    showTimerAlarm(alarm)
                }
            } catch (e) { showNotice(String(e)) }
        }
    }

    property var notificationReader: null
    property string notificationCommand: ""
    property var pendingAlarm: null

    function finishNotification() {
        notificationTimeout.stop()
        if (notificationReader) {
            if (notificationCommand) notificationReader.disconnectSource(notificationCommand)
            notificationReader.destroy()
            notificationReader = null
        }
        notificationCommand = ""
        pendingAlarm = null
    }

    function fallbackAlarm(alarm) {
        alarmPopup.taskId = alarm.id
        alarmPopup.taskTitle = alarm.title
        alarmPopup.minutes = alarm.minutes
        alarmPopup.show()
        alarmPopup.raise()
        alarmPopup.requestActivate()
    }

    function showTimerAlarm(alarm) {
        if (pendingAlarm) fallbackAlarm(pendingAlarm)
        finishNotification()
        pendingAlarm = alarm
        // The task is encoded as inert command data; do not interpolate shell metacharacters.
        var encoded = encodeURIComponent(JSON.stringify({title:alarm.title,minutes:alarm.minutes})).replace(/[!'()*]/g,function(c){
            return "%" + c.charCodeAt(0).toString(16)
        })
        if (!/^[a-zA-Z0-9_.~%-]+$/.test(encoded)) {
            finishNotification()
            fallbackAlarm(alarm)
            return
        }
        try {
            notificationReader = Qt.createQmlObject(
                "import QtQuick\nimport org.kde.plasma.plasma5support as P5\nP5.DataSource { engine: \"executable\"; connectedSources: [] }",
                root, "TodoAlarmNotification")
            notificationCommand = "python3 -c 'import sys,json,urllib.parse,html,shutil,subprocess; a=json.loads(urllib.parse.unquote(sys.argv[1])); body=html.escape(str(a[\"title\"]))+\" \u2014 \"+str(a[\"minutes\"])+\" min estimated. Timer continues until paused.\"; n=shutil.which(\"notify-send\"); r=subprocess.run([n,\"--urgency=critical\",\"--expire-time=0\",\"--app-name=TaskForge\",\"--icon=appointment-reminder\",\"--\",\"Time is up!\",body],timeout=5) if n else None; sys.exit(0) if r is not None and r.returncode==0 else None; b=shutil.which(\"busctl\"); sys.exit(1) if not b else None; r=subprocess.run([b,\"--user\",\"call\",\"org.freedesktop.Notifications\",\"/org/freedesktop/Notifications\",\"org.freedesktop.Notifications\",\"Notify\",\"susssasa{sv}i\",\"TaskForge\",\"0\",\"appointment-reminder\",\"Time is up!\",body,\"0\",\"1\",\"urgency\",\"y\",\"2\",\"0\"],timeout=5); sys.exit(r.returncode)' " + encoded
            notificationReader.newData.connect(function(sourceName,data) {
                if (sourceName !== root.notificationCommand || data["exit code"] === undefined) return
                var failed = Number(data["exit code"]) !== 0
                var previous = root.pendingAlarm
                root.finishNotification()
                if (failed && previous) root.fallbackAlarm(previous)
            })
            notificationTimeout.start()
            notificationReader.connectSource(notificationCommand)
        } catch (e) {
            finishNotification()
            fallbackAlarm(alarm)
        }
    }

    Timer {
        id: notificationTimeout
        interval: 8000
        repeat: false
        onTriggered: {
            var previous = root.pendingAlarm
            root.finishNotification()
            if (previous) root.fallbackAlarm(previous)
        }
    }

    Window {
        id: alarmPopup
        visible: false
        width: 350
        height: 190
        title: "Task timer"
        flags: Qt.Dialog | Qt.WindowStaysOnTopHint
        modality: Qt.NonModal
        color: Kirigami.Theme.backgroundColor
        property int taskId: -1
        property string taskTitle: ""
        property int minutes: 0

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 8
            RowLayout {
                Kirigami.Icon {
                    source: "appointment-reminder"
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                }
                QQC2.Label {
                    text: "Time's up!"
                    font.bold: true
                    font.pixelSize: 21
                    color: Kirigami.Theme.textColor
                }
            }
            QQC2.Label {
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: alarmPopup.taskTitle
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Kirigami.Theme.textColor
            }
            QQC2.Label {
                text: alarmPopup.minutes + " min estimated"
                color: Kirigami.Theme.disabledTextColor
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                QQC2.Button {
                    text: "Pause timer"
                    visible: alarmPopup.taskId > 0
                    onClicked: {
                        Storage.pauseTaskTimer(alarmPopup.taskId)
                        root.loadTodos()
                        alarmPopup.hide()
                    }
                }
                QQC2.Button {
                    text: "Dismiss"
                    onClicked: alarmPopup.hide()
                }
            }
        }
    }
    property string selectedProject: ""
    property string notice: ""

    Timer {
        id: noticeTimer
        interval: 4200
        repeat: false
        onTriggered: root.notice = ""
    }

    function showNotice(message) {
        notice = message
        noticeTimer.restart()
    }

    function selectProject(key) {
        selectedProject = key
        var state = Object.assign({}, collapsedProjects)
        state[key] = false
        collapsedProjects = state
    }

    function folderOrder(key) {
        return projectDetails[key] && typeof projectDetails[key].order === "number" ?
            projectDetails[key].order : Number(key)
    }

    function moveTask(id, direction) {
        try {
            Storage.moveSubtask(id, direction, currentFilter)
            loadTodos()
        } catch (e) { showNotice(String(e)) }
    }

    function moveFolder(key, direction) {
        try {
            Storage.moveProject(key, direction)
            loadTodos()
        } catch (e) { showNotice(String(e)) }
    }
    property string currentFilter: "all" // all, active, completed

    Component.onCompleted: {
        Storage.initDatabase(plasmoid)
        loadTodos()
    }

    // Auto-refresh every second to sync between instances
    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            root.clockNow = Date.now()
            root.loadTodos()
            root.checkTimerAlarms()
        }
    }


    property var collapsedProjects: ({})

    property var planContext: ({name: "", description: ""})
    property var projectDetails: ({})
    property var projectNames: ({})

    function priorityColor(p) {
        return ["#ef7777", "#e7b85c", "#76a9ef", "#9299a3"][p] || Kirigami.Theme.textColor
    }

    function toggleProject(key) {
        var state = Object.assign({}, collapsedProjects)
        state[key] = !state[key]
        collapsedProjects = state
    }

    function projectPriority(key) {
        var found = false
        var priority = 3
        for (var i = 0; i < todos.length; i++) {
            var match = todos[i].title.match(/^\[P([0-3])\]\s+(\d+)\./)
            if (match && match[2] === key) {
                found = true
                priority = Math.min(priority, Number(match[1]))
            }
        }
        return found ? priority : (projectDetails[key] ? projectDetails[key].priority : 2)
    }

    function buildProjectModel() {
        var groups = {}
        var standalone = []
        var items = []

        for (var i = 0; i < todos.length; i++) {
            var todo = todos[i]
            var match = todo.title.match(/^\[P([0-3])\]\s+(\d+)\.(\d+)\s*[—-]\s*(.*)$/)

            if (!match) {
                standalone.push(todo)
                continue
            }

            var key = match[2]

            if (!groups[key]) {
                groups[key] = {
                    priority: Number(match[1]),
                    tasks: [],
                    completed: 0
                }
            }

            groups[key].priority = Math.min(groups[key].priority, Number(match[1]))
            groups[key].tasks.push({
                todo: todo,
                order: Number(match[3]),
                title: match[4]
            })

            if (todo.completed)
                groups[key].completed++
        }

        // Manually created folders remain visible even before they have tasks.
        Object.keys(projectDetails).forEach(function(key) {
            if (!groups[key]) groups[key] = {priority: projectDetails[key].priority, tasks: [], completed: 0}
        })
        var keys = Object.keys(groups).sort(function(a,b) {
            return groups[a].priority - groups[b].priority || folderOrder(a) - folderOrder(b) || Number(a) - Number(b)
        })

        for (var j = 0; j < keys.length; j++) {
            var id = keys[j]
            var group = groups[id]

            var visibleTasks = group.tasks.filter(function(t) {
                return currentFilter === "all" ||
                    (currentFilter === "active" && !t.todo.completed) ||
                    (currentFilter === "completed" && t.todo.completed)
            })

            if (!visibleTasks.length && (group.tasks.length || currentFilter === "completed")) continue

            items.push({
                type: "project",
                key: id,
                text: projectNames[id] || ("Project " + id),
                priority: group.priority,
                completed: group.completed,
                total: group.tasks.length
            })

            if (!collapsedProjects[id]) {
                visibleTasks.sort(function(a,b) {
                    return a.order - b.order
                })

                for (var k = 0; k < visibleTasks.length; k++) {
                    items.push({
                        type: "todo",
                        nested: true,
                        projectKey: id,
                        displayTitle: visibleTasks[k].title,
                        data: visibleTasks[k].todo
                    })
                }
            }
        }

        var addedHeader = false

        for (var n = 0; n < standalone.length; n++) {
            var task = standalone[n]

            if (currentFilter === "active" && task.completed) continue
            if (currentFilter === "completed" && !task.completed) continue

            if (!addedHeader) {
                items.push({type: "header", text: "Other Tasks"})
                addedHeader = true
            }

            items.push({type: "todo", nested: false, data: task})
        }

        return items
    }

    function loadTodos() {
        var fresh = Storage.getAllTodos(plasmoid)
        if (JSON.stringify(fresh) !== JSON.stringify(todos)) todos = fresh
        var meta = Storage.getContextData()
        if (JSON.stringify(meta.timers) !== JSON.stringify(taskTimers)) taskTimers = meta.timers
        clockNow = Date.now()
        if (JSON.stringify(meta.context) !== JSON.stringify(planContext)) planContext = meta.context
        if (JSON.stringify(meta.details) !== JSON.stringify(projectDetails)) projectDetails = meta.details
        var names = Storage.getProjectNames()
        Object.keys(meta.details).forEach(function(key) {
            if (!names[key]) names[key] = "Project " + key
        })
        fresh.forEach(function(t) {
            var m = t.title.match(/^\[P[0-3]\]\s+(\d+)\./)
            if (m && !names[m[1]]) names[m[1]] = "Project " + m[1]
        })
        if (JSON.stringify(names) !== JSON.stringify(projectNames))
            projectNames = names
    }

    function addTodo(text, estimate) {
        if (text.trim() === "") return false
        try {
            text = Storage.titleWithEstimate(text,estimate)
            if (selectedProject) {
                Storage.addProjectTodo(selectedProject, text)
                selectProject(selectedProject)
            } else Storage.addTodo(plasmoid, text)
            if (currentFilter === "completed") currentFilter = "active"
            loadTodos()
            return true
        } catch (e) {
            showNotice(String(e))
            return false
        }
    }

    function toggleTodo(id) {
        Storage.toggleTodo(plasmoid, id)
        loadTodos()
    }

    function deleteTodo(id) {
        Storage.deleteTodo(plasmoid, id)
        loadTodos()
    }

    function clearAllTodos() {
        Storage.clearAll(plasmoid)
        loadTodos()
    }

    function loadSampleData() {
        Storage.loadSampleData(plasmoid)
        loadTodos()
    }

    function getDateLabel(dateString) {
        const todoDate = new Date(dateString)
        const today = new Date()
        today.setHours(0, 0, 0, 0)

        const yesterday = new Date(today)
        yesterday.setDate(yesterday.getDate() - 1)

        const todoDateOnly = new Date(todoDate)
        todoDateOnly.setHours(0, 0, 0, 0)

        const diffDays = Math.floor((today - todoDateOnly) / (1000 * 60 * 60 * 24))

        if (diffDays === 0) return "Today"
        if (diffDays === 1) return "Yesterday"
        if (diffDays < 7) {
            const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
            return days[todoDate.getDay()]
        }

        const months = ["January", "February", "March", "April", "May", "June",
                       "July", "August", "September", "October", "November", "December"]
        return todoDate.getDate() + " " + months[todoDate.getMonth()]
    }

    function getFilteredTodos() {
        var filtered = []
        for (var i = 0; i < todos.length; i++) {
            var todo = todos[i]
            if (currentFilter === "all") {
                filtered.push(todo)
            } else if (currentFilter === "active" && !todo.completed) {
                filtered.push(todo)
            } else if (currentFilter === "completed" && todo.completed) {
                filtered.push(todo)
            }
        }
        return filtered
    }

    function getTodoCount(filter) {
        var count = 0
        for (var i = 0; i < todos.length; i++) {
            if (filter === "all") {
                count++
            } else if (filter === "active" && !todos[i].completed) {
                count++
            } else if (filter === "completed" && todos[i].completed) {
                count++
            }
        }
        return count
    }

    function groupTodosByDate() {
        const groups = {}
        const filtered = getFilteredTodos()

        for (let i = 0; i < filtered.length; i++) {
            const todo = filtered[i]
            const dateLabel = getDateLabel(todo.created_at)

            if (!groups[dateLabel]) {
                groups[dateLabel] = []
            }
            groups[dateLabel].push(todo)
        }

        return groups
    }


    // Compact representation (for panel)
    compactRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
        Layout.preferredHeight: Kirigami.Units.iconSizes.medium

        Kirigami.Icon {
            id: icon
            anchors.fill: parent
            source: "view-list-details"
            active: mouseArea.containsMouse

            // Badge showing number of incomplete todos
            Rectangle {
                visible: {
                    var incomplete = 0
                    for (var i = 0; i < root.todos.length; i++) {
                        if (!root.todos[i].completed) incomplete++
                    }
                    return incomplete > 0
                }
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: -4
                anchors.topMargin: -4
                width: Math.max(16, badgeText.width + 6)
                height: 16
                radius: 8
                color: Kirigami.Theme.highlightColor

                QQC2.Label {
                    id: badgeText
                    anchors.centerIn: parent
                    text: {
                        var incomplete = 0
                        for (var i = 0; i < root.todos.length; i++) {
                            if (!root.todos[i].completed) incomplete++
                        }
                        return incomplete > 99 ? "99+" : incomplete.toString()
                    }
                    color: "white"
                    font.pixelSize: 10
                    font.bold: true
                }
            }
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.expanded = !root.expanded
        }
    }

    fullRepresentation: ColumnLayout {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumHeight: Kirigami.Units.gridUnit * 25
        Layout.preferredWidth: Kirigami.Units.gridUnit * 25
        Layout.preferredHeight: Kirigami.Units.gridUnit * 35
        spacing: 0

        // Header
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: headerColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
            color: Kirigami.Theme.backgroundColor

            ColumnLayout {
                id: headerColumn
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                // Input field with Add button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.TextField {
                        id: inputField
                        Layout.fillWidth: true
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 2.5
                        placeholderText: root.selectedProject ? "Add a subtask..." : "Add a task..."
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing

                        Keys.onReturnPressed: {
                            if (root.addTodo(text, estimateInput.text)) {
                                text = ""
                                estimateInput.text = ""
                            }
                        }
                    }

                    QQC2.TextField {
                        id: estimateInput
                        Layout.preferredWidth: 65
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 2.5
                        placeholderText: "min"
                        inputMethodHints: Qt.ImhDigitsOnly
                        validator: IntValidator { bottom: 1; top: 100000 }
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Estimated time in minutes (optional)"
                        Keys.onReturnPressed: {
                            if (root.addTodo(inputField.text, text)) {
                                inputField.text = ""
                                text = ""
                            }
                        }
                    }

                    QQC2.Button {
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 2.5
                        text: "Add"
                        icon.name: "list-add"
                        highlighted: true
                        leftPadding: Kirigami.Units.largeSpacing * 1.5
                        rightPadding: Kirigami.Units.largeSpacing * 1.5
                        onClicked: {
                            if (root.addTodo(inputField.text, estimateInput.text)) {
                                inputField.text = ""
                                estimateInput.text = ""
                            }
                        }
                    }
                }


                RowLayout {
                    visible: root.selectedProject !== ""
                    Layout.fillWidth: true
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: "Add to: " + (root.projectNames[root.selectedProject] || root.selectedProject)
                        color: root.priorityColor(root.projectPriority(root.selectedProject))
                        elide: Text.ElideRight
                    }
                    QQC2.ToolButton {
                        icon.name: "edit-clear"
                        onClicked: root.selectedProject = ""
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Clear folder selection"
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    QQC2.Button {
                        Layout.fillWidth: true
                        text: "New Plan"
                        icon.name: "document-new"
                        highlighted: true
                        onClicked: transferPanel.copyAiTemplate()
                        hoverEnabled: true
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: 450
                        QQC2.ToolTip.text: "Copy a blank AI template.\nPaste it with your raw tasks into an AI to create a new plan."
                    }
                    QQC2.Button {
                        Layout.fillWidth: true
                        text: "Sync"
                        icon.name: "document-open"
                        onClicked: transferPanel.openFileSync()
                        hoverEnabled: true
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: 450
                        QQC2.ToolTip.text: "Import an updated JSON plan.\nPreview changes before replacing your tasks."
                    }
                    QQC2.Button {
                        Layout.fillWidth: true
                        text: "Export"
                        icon.name: "document-export"
                        onClicked: transferPanel.openFileExport()
                        hoverEnabled: true
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: 450
                        QQC2.ToolTip.text: "Save your current plan as JSON.\nBack it up or share it with an AI."
                    }
                    QQC2.ToolButton {
                        icon.name: "application-menu"
                        onClicked: actionsMenu.open()
                        hoverEnabled: true
                        QQC2.ToolTip.visible: hovered && !actionsMenu.opened
                        QQC2.ToolTip.delay: 450
                        QQC2.ToolTip.text: "More actions: projects, context, bulk add and restore."
                        QQC2.Menu {
                            id: actionsMenu
                            y: parent.height
                            QQC2.MenuItem { text: "Edit context"; onTriggered: contextPanel.openMode("context") }
                            QQC2.MenuItem {
                                text: "New / edit project"
                                onTriggered: contextPanel.openMode("project", root.selectedProject)
                            }
                            QQC2.MenuSeparator {}
                            QQC2.MenuItem { text: "Bulk add"; onTriggered: transferPanel.openMode("add") }
                            QQC2.MenuItem { text: "Paste JSON"; onTriggered: transferPanel.openMode("sync") }
                            QQC2.MenuItem { text: "Restore last backup"; onTriggered: transferPanel.openMode("restore") }
                            QQC2.MenuSeparator {}
                            QQC2.MenuItem {
                                text: "Test timer alarm"
                                onTriggered: root.showTimerAlarm({id:-1,title:"Test task — alarm preview",minutes:1})
                            }
                        }
                    }
                }

                // Filters
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.Button {
                        text: "All " + root.getTodoCount("all")
                        checkable: true
                        checked: root.currentFilter === "all"
                        flat: !checked
                        onClicked: root.currentFilter = "all"
                    }

                    QQC2.Button {
                        text: "Active " + root.getTodoCount("active")
                        checkable: true
                        checked: root.currentFilter === "active"
                        flat: !checked
                        onClicked: root.currentFilter = "active"
                    }

                    QQC2.Button {
                        text: "Completed " + root.getTodoCount("completed")
                        checkable: true
                        checked: root.currentFilter === "completed"
                        flat: !checked
                        onClicked: root.currentFilter = "completed"
                    }

                    Item { Layout.fillWidth: true }
                }
            }
        }


        // Inline time editor stays local to the expanded widget.
        ColumnLayout {
            id: timeEditor
            visible: false
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            property int taskId: -1
            Connections {
                target: root
                function onEditTaskTime(id, title) {
                    timeEditor.taskId = id
                    var minutes = Storage.estimateMinutes(title)
                    editMinutes.text = minutes > 0 ? String(minutes) : ""
                    timeEditor.visible = true
                    editMinutes.forceActiveFocus()
                }
                function onResetTaskTime(id) {
                    try { Storage.resetTaskTimer(id); root.loadTodos(); root.showNotice("Timer reset.") }
                    catch (e) { root.showNotice(String(e)) }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                QQC2.Label { text: "Estimate (min)" }
                QQC2.TextField {
                    id: editMinutes
                    Layout.fillWidth: true
                    placeholderText: "None"
                    validator: IntValidator { bottom: 1; top: 100000 }
                    inputMethodHints: Qt.ImhDigitsOnly
                }
                QQC2.Button {
                    text: "Save"
                    onClicked: {
                        try {
                            Storage.updateTaskEstimate(timeEditor.taskId, editMinutes.text)
                            root.loadTodos()
                            timeEditor.visible = false
                        } catch (e) { root.showNotice(String(e)) }
                    }
                }
                QQC2.ToolButton {
                    icon.name: "edit-clear"
                    onClicked: timeEditor.visible = false
                }
            }
        }

        QQC2.Label {
            visible: root.notice.length > 0
            text: root.notice
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            wrapMode: Text.Wrap
        }

        ColumnLayout {
            id: contextPanel
            visible: false
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            property string mode: "context"
            property var keys: []
            property string selectedKey: ""

            function loadFields(key) {
                selectedKey = key
                editStatus.text = ""
                if (mode === "context") {
                    editName.text = root.planContext.name || ""
                    editDescription.text = root.planContext.description || ""
                } else {
                    editName.text = key ? (root.projectNames[key] || "Project " + key) : ""
                    editDescription.text = key && root.projectDetails[key] ? root.projectDetails[key].description : ""
                    editPriority.currentIndex = key ? root.projectPriority(key) : 2
                }
            }

            function openMode(value, key) {
                if (visible && mode === value && key === undefined) {
                    visible = false
                    return
                }
                transferPanel.finishReader()
                transferPanel.visible = false
                transferPanel.plan = null
                mode = value
                keys = Object.keys(root.projectNames).sort(function(a,b) { return Number(a)-Number(b) })
                projectSelector.currentIndex = key ? keys.indexOf(key) + 1 : 0
                loadFields(key || "")
                visible = true
            }

            QQC2.ComboBox {
                id: projectSelector
                visible: contextPanel.mode === "project"
                Layout.fillWidth: true
                model: ["+ New Project"].concat(contextPanel.keys.map(function(k) {
                    return k + " — " + (root.projectNames[k] || "Project " + k)
                }))
                onActivated: function(index) {
                    contextPanel.loadFields(index > 0 ? contextPanel.keys[index-1] : "")
                }
            }

            QQC2.Label {
                text: contextPanel.mode === "context" ? "General project name" : "Folder name"
            }
            QQC2.TextField {
                id: editName
                Layout.fillWidth: true
                maximumLength: 200
                placeholderText: contextPanel.mode === "context" ? "My plan or workspace..." : "Project name..."
            }
            QQC2.ComboBox {
                id: editPriority
                visible: contextPanel.mode === "project"
                Layout.fillWidth: true
                model: ["P0 — Urgent", "P1 — High", "P2 — Medium", "P3 — Low"]
            }

            QQC2.Label {
                text: contextPanel.mode === "context" ? "General context and goals" : "Project description"
            }
            QQC2.ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: 110
                QQC2.TextArea {
                    id: editDescription
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    placeholderText: "What should future chats know?"
                }
            }
            RowLayout {
                Layout.fillWidth: true
                QQC2.Button {
                    Layout.fillWidth: true
                    text: contextPanel.mode === "context" ? "Save Context" :
                          contextPanel.selectedKey ? "Save Project" : "Create Project"
                    enabled: contextPanel.mode === "context" || editName.text.trim().length > 0
                    onClicked: {
                        try {
                            if (contextPanel.mode === "context") {
                                Storage.saveContext(editName.text, editDescription.text)
                                root.loadTodos()
                                root.showNotice("Context saved.")
                                contextPanel.visible = false
                            } else {
                                var key = Storage.saveProject(contextPanel.selectedKey, editName.text,
                                                              editDescription.text, editPriority.currentIndex,
                                                              root.projectNames)
                                root.loadTodos()
                                contextPanel.keys = Object.keys(root.projectNames).sort(function(a,b) { return Number(a)-Number(b) })
                                projectSelector.currentIndex = contextPanel.keys.indexOf(key) + 1
                                contextPanel.loadFields(key)
                                root.selectProject(key)
                                root.showNotice("Project saved. Add subtasks using the top field.")
                                contextPanel.visible = false
                            }
                        } catch (e) { editStatus.text = String(e) }
                    }
                }
                QQC2.Button {
                    text: "Close"
                    onClicked: contextPanel.visible = false
                }
            }
            QQC2.Label {
                id: editStatus
                Layout.fillWidth: true
                visible: text.length > 0
                text: ""
                wrapMode: Text.Wrap
            }
        }

        ColumnLayout {
            id: transferPanel
            visible: false
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.topMargin: 6
            Layout.bottomMargin: 6

            property string mode: "add"
            property var plan: null
            property bool restoreArmed: false
            property bool pasteMode: false
            property bool readingFile: false
            property var fileReader: null
            property string readerCommand: ""

            function finishReader() {
                readerTimeout.stop()
                if (fileReader) {
                    if (readerCommand) fileReader.disconnectSource(readerCommand)
                    fileReader.destroy()
                    fileReader = null
                }
                readerCommand = ""
                readingFile = false
            }

            function previewCurrent() {
                plan = null
                restoreArmed = false
                try {
                    var p = Storage.previewSync(transferInput.text)
                    plan = p
                    transferStatus.text = (p.newPlan ? "NEW PLAN: all existing tasks, projects and context will be replaced.\n" : "") +
                        "Keep: " + p.unchanged + " | Update: " + p.changed +
                        " | New: " + p.added + "\nRemove completed: " + p.completed +
                        " | Remove pending: " + p.omitted + "\nFinal tasks: " + p.tasks.length +
                        (p.metaChanged ? "\nProject/context metadata will be updated." : "") +
                        (p.omitted > 0 ? "\nWarning: omitted pending tasks will be deleted." : "")
                } catch (e) { transferStatus.text = String(e) }
            }

            function readSelectedFile(url) {
                finishReader()
                plan = null
                transferInput.text = ""
                transferStatus.text = "Reading selected file..."
                // Only a shell-safe encoded file URL is passed as an argument.
                // The JSON itself is read as data and is never executed.
                var encoded = encodeURIComponent(String(url)).replace(/[!'()*]/g, function(c) {
                    return "%" + c.charCodeAt(0).toString(16)
                })
                if (!/^[a-zA-Z0-9_.~%-]+$/.test(encoded)) {
                    transferStatus.text = "Invalid file path."
                    return
                }
                try {
                    fileReader = Qt.createQmlObject(
                        "import QtQuick\nimport org.kde.plasma.plasma5support as P5\nP5.DataSource { engine: \"executable\"; connectedSources: [] }",
                        transferPanel, "TodoFileReader")
                    readerCommand = "python3 -c 'import sys,json,pathlib,urllib.parse; u=urllib.parse.urlsplit(urllib.parse.unquote(sys.argv[1])); sys.exit(\"Only local files are supported\") if u.scheme!=\"file\" or u.netloc not in (\"\",\"localhost\") else None; p=pathlib.Path(urllib.parse.unquote(u.path)); sys.exit(\"Not a regular file\") if not p.is_file() else None; raw=p.open(\"rb\").read(1048577); sys.exit(\"File exceeds 1 MiB\") if len(raw)>1048576 else None; obj=json.loads(raw.decode(\"utf-8-sig\")); print(json.dumps(obj,ensure_ascii=True,indent=2))' " + encoded
                    readingFile = true
                    fileReader.newData.connect(function(sourceName, data) {
                        if (sourceName !== transferPanel.readerCommand || data["exit code"] === undefined) return
                        var output = String(data["stdout"] || "")
                        var error = String(data["stderr"] || "").trim()
                        var success = Number(data["exit code"]) === 0
                        transferPanel.finishReader()
                        if (!transferPanel.visible || transferPanel.mode !== "sync") return
                        if (!success) {
                            transferStatus.text = "Cannot load JSON: " + (error.split("\n").pop() || "Read failed.")
                            return
                        }
                        transferInput.text = output.trim()
                        transferPanel.previewCurrent()
                    })
                    readerTimeout.start()
                    fileReader.connectSource(readerCommand)
                } catch (e) {
                    finishReader()
                    transferStatus.text = "File reader unavailable. You can still paste the JSON. " + String(e)
                }
            }

            Timer {
                id: readerTimeout
                interval: 15000
                repeat: false
                onTriggered: {
                    transferPanel.finishReader()
                    if (transferPanel.mode === "export") {
                        transferPanel.visible = true
                        transferStatus.text = "Save timed out. Check the destination before trying again, or copy the JSON."
                    } else transferStatus.text = "File read timed out. Paste the JSON or try again."
                }
            }

            Dialogs.FileDialog {
                id: importDialog
                title: "Select updated task plan"
                fileMode: Dialogs.FileDialog.OpenFile
                nameFilters: ["JSON task plans (*.json)", "All files (*)"]
                currentFolder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)
                onAccepted: transferPanel.readSelectedFile(selectedFile)
                onRejected: {
                    if (!transferPanel.plan) transferPanel.visible = false
                }
            }

            function openFileSync() {
                finishReader()
                contextPanel.visible = false
                mode = "sync"
                pasteMode = false
                plan = null
                transferInput.text = ""
                transferStatus.text = ""
                visible = true
                importDialog.open()
            }

            Dialogs.FileDialog {
                id: exportDialog
                title: "Save task plan"
                fileMode: Dialogs.FileDialog.SaveFile
                nameFilters: ["JSON task plans (*.json)"]
                defaultSuffix: "json"
                currentFolder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)
                onAccepted: transferPanel.saveSelectedFile(selectedFile)
                onRejected: transferPanel.visible = false
            }

            function copyAiTemplate() {
                finishReader()
                contextPanel.visible = false
                mode = "export"
                plan = null
                visible = true
                try {
                    transferInput.text = Storage.exportAiTemplate()
                    transferInput.selectAll()
                    transferInput.copy()
                    visible = false
                    root.showNotice("Blank AI template copied. Paste it with your task list into an assistant.")
                } catch (e) { transferStatus.text = String(e) }
            }

            function openFileExport() {
                finishReader()
                contextPanel.visible = false
                mode = "export"
                plan = null
                visible = false
                try {
                    transferInput.text = Storage.exportSync(root.projectNames)
                    exportDialog.selectedFile = String(exportDialog.currentFolder).replace(/\/$/, "") +
                        "/task-plan-" + new Date().toISOString().slice(0,10) + ".json"
                    exportDialog.open()
                } catch (e) {
                    visible = true
                    transferStatus.text = String(e)
                }
            }

            function encodeFileArg(value) {
                return encodeURIComponent(String(value)).replace(/[!'()*]/g, function(c) {
                    return "%" + c.charCodeAt(0).toString(16)
                })
            }

            function saveSelectedFile(url) {
                finishReader()
                visible = true
                transferStatus.text = "Saving JSON..."
                try {
                    var pathArg = encodeFileArg(url)
                    var dataArg = encodeFileArg(transferInput.text)
                    if (!/^[a-zA-Z0-9_.~%-]+$/.test(pathArg) ||
                        !/^[a-zA-Z0-9_.~%-]+$/.test(dataArg))
                        throw new Error("Invalid file path or JSON.")
                    if (pathArg.length + dataArg.length > 100000)
                        throw new Error("Plan too large for direct export. Use Copy JSON and save it in a text editor.")
                    fileReader = Qt.createQmlObject(
                        "import QtQuick\nimport org.kde.plasma.plasma5support as P5\nP5.DataSource { engine: \"executable\"; connectedSources: [] }",
                        transferPanel, "TodoFileWriter")
                    readerCommand = "python3 -c 'exec(\"import sys,json,pathlib,urllib.parse,os,tempfile\\nurl=urllib.parse.urlsplit(urllib.parse.unquote(sys.argv[1]))\\nif url.scheme!=\\\"file\\\" or url.netloc not in (\\\"\\\",\\\"localhost\\\"):\\n    sys.exit(\\\"Only local files are supported\\\")\\npath=pathlib.Path(urllib.parse.unquote(url.path))\\nif not path.is_absolute() or not path.parent.is_dir() or (path.exists() and not path.is_file()):\\n    sys.exit(\\\"Invalid destination\\\")\\nraw=urllib.parse.unquote(sys.argv[2],errors=\\\"strict\\\")\\njson.loads(raw)\\ntmp=None\\ntry:\\n    with tempfile.NamedTemporaryFile(mode=\\\"w\\\",encoding=\\\"utf-8\\\",dir=path.parent,prefix=\\\".todo-export-\\\",delete=False) as f:\\n        tmp=f.name\\n        f.write(raw)\\n        f.write(\\\"\\\\n\\\")\\n        f.flush()\\n        os.fsync(f.fileno())\\n    os.replace(tmp,path)\\n    tmp=None\\nfinally:\\n    if tmp is not None:\\n        os.unlink(tmp)\\n\")' " + pathArg + " " + dataArg
                    readingFile = true
                    fileReader.newData.connect(function(sourceName, data) {
                        if (sourceName !== transferPanel.readerCommand || data["exit code"] === undefined) return
                        var success = Number(data["exit code"]) === 0
                        var error = String(data["stderr"] || "").trim()
                        transferPanel.finishReader()
                        if (transferPanel.mode !== "export") return
                        if (success) {
                            transferPanel.visible = false
                            transferInput.text = ""
                            root.showNotice("JSON file saved.")
                        } else {
                            transferStatus.text = "Save failed: " + (error.split("\n").pop() || "Unknown error.")
                        }
                    })
                    readerTimeout.start()
                    fileReader.connectSource(readerCommand)
                } catch (e) {
                    finishReader()
                    transferStatus.text = String(e)
                }
            }

            function openMode(value) {
                finishReader()
                if (visible && mode === value) {
                    visible = false
                    return
                }
                contextPanel.visible = false
                mode = value
                pasteMode = value === "sync"
                plan = null
                restoreArmed = false
                transferStatus.text = ""
                transferInput.text = ""
                visible = true
                if (value === "restore") {
                    restoreArmed = true
                    transferStatus.text = "Replace the current tasks and context with the last sync backup?"
                }
                if (value === "export") {
                    try {
                        transferInput.text = Storage.exportSync(root.projectNames)
                        transferInput.selectAll()
                    } catch (e) { transferStatus.text = String(e) }
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: transferPanel.mode === "add" || (transferPanel.mode === "sync" && transferPanel.pasteMode)
                text: transferPanel.mode === "add" ? "Add one task per line." : "Paste the updated plan."
            }

            QQC2.ScrollView {
                Layout.fillWidth: true
                visible: transferPanel.mode === "add" || transferPanel.mode === "export" ||
                         (transferPanel.mode === "sync" && transferPanel.pasteMode)
                Layout.preferredHeight: 130
                QQC2.TextArea {
                    id: transferInput
                    readOnly: transferPanel.mode === "export"
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    placeholderText: transferPanel.mode === "sync" ? "Paste updated JSON..." : "Paste tasks..."
                    onTextChanged: {
                        transferPanel.plan = null
                        transferPanel.restoreArmed = false
                        transferStatus.text = ""
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                QQC2.Button {
                    Layout.fillWidth: true
                    visible: transferPanel.mode === "add"
                    text: "Add All Tasks"
                    enabled: transferInput.text.trim().length > 0 &&
                             transferInput.text.trim().charAt(0) !== "{"
                    onClicked: {
                        var lines = transferInput.text.split(/\r?\n/)
                        for (var i = 0; i < lines.length; i++) {
                            var task = lines[i].trim()
                            if (task.length > 0) root.addTodo(task)
                        }
                        root.loadTodos()
                        transferInput.text = ""
                        transferPanel.visible = false
                    }
                }
                QQC2.Button {
                    Layout.fillWidth: true
                    visible: transferPanel.mode === "export"
                    text: "Copy JSON"
                    enabled: !transferPanel.readingFile && transferInput.text.length > 0
                    onClicked: {
                        transferInput.selectAll()
                        transferInput.copy()
                        transferStatus.text = "Copied."
                    }
                }
                QQC2.Button {
                    Layout.fillWidth: true
                    visible: transferPanel.mode === "sync" && transferPanel.pasteMode
                    text: "Preview Sync"
                    enabled: !transferPanel.readingFile && transferInput.text.trim().length > 0
                    onClicked: transferPanel.previewCurrent()
                }
                QQC2.Button {
                    Layout.fillWidth: true
                    visible: transferPanel.mode === "sync"
                    text: "Apply Sync"
                    enabled: !transferPanel.readingFile && transferPanel.plan !== null
                    onClicked: {
                        try {
                            Storage.applySync(transferPanel.plan)
                            root.loadTodos()
                            transferInput.text = ""
                            transferPanel.plan = null
                            transferPanel.visible = false
                            root.showNotice("Synced. Previous list backed up.")
                        } catch (e) {
                            transferPanel.plan = null
                            transferStatus.text = String(e)
                        }
                    }
                }
                QQC2.Button {
                    text: "Cancel"
                    onClicked: {
                        transferPanel.finishReader()
                        transferPanel.plan = null
                        transferPanel.visible = false
                    }
                }
            }

            QQC2.Label {
                id: transferStatus
                Layout.fillWidth: true
                visible: text.length > 0
                wrapMode: Text.Wrap
                text: ""
            }

            QQC2.Button {
                Layout.fillWidth: true
                visible: transferPanel.mode === "restore"
                enabled: !transferPanel.readingFile
                text: "Confirm Restore"
                onClicked: {
                    transferPanel.plan = null
                    if (!transferPanel.restoreArmed) {
                        transferPanel.restoreArmed = true
                        transferStatus.text = "Restore replaces the current list with the previous snapshot. Click again to confirm."
                        return
                    }
                    transferPanel.restoreArmed = false
                    try {
                        Storage.restoreSyncBackup()
                        root.loadTodos()
                        transferInput.text = ""
                        transferPanel.visible = false
                        root.showNotice("Backup restored.")
                    } catch (e) { transferStatus.text = String(e) }
                }
            }
        }

        // Separator
        Kirigami.Separator {
            Layout.fillWidth: true
        }


        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: 10
            text: "Overall progress: " + root.getTodoCount("completed") + "/" + root.todos.length
        }

        QQC2.ProgressBar {
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            from: 0
            to: Math.max(1, root.todos.length)
            value: root.getTodoCount("completed")
        }

        // Todo list
        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: todoListView
                clip: true
                spacing: 0

                model: root.buildProjectModel()

                delegate: Loader {
                    width: todoListView.width
                    sourceComponent: modelData.type === "project" ? projectComponent : (modelData.type === "header" ? headerComponent : todoComponent)

                    property var itemData: modelData
                }
            }
        }
    }


    Component {
        id: projectComponent

        QQC2.ItemDelegate {
            width: parent ? parent.width : 300
            height: Kirigami.Units.gridUnit * 3.8

            highlighted: root.selectedProject === itemData.key
            onClicked: root.selectProject(itemData.key)

            contentItem: ColumnLayout {
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true

                    QQC2.ToolButton {
                        icon.name: root.collapsedProjects[itemData.key] ? "go-next" : "go-down"
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        onClicked: root.toggleProject(itemData.key)
                    }

                    Kirigami.Icon {
                        source: "folder"
                        color: root.priorityColor(itemData.priority)
                        isMask: true
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                    }

                    QQC2.Label {
                        text: itemData.text
                        color: root.priorityColor(itemData.priority)
                        font.bold: true
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }

                    QQC2.ToolButton {
                        visible: root.selectedProject === itemData.key
                        icon.name: "go-up"
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        onClicked: root.moveFolder(itemData.key, -1)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Move folder up within priority"
                    }
                    QQC2.ToolButton {
                        visible: root.selectedProject === itemData.key
                        icon.name: "go-down"
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        onClicked: root.moveFolder(itemData.key, 1)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Move folder down within priority"
                    }
                    QQC2.Label {
                        text: "P" + itemData.priority
                        color: root.priorityColor(itemData.priority)
                        font.bold: true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    QQC2.ProgressBar {
                        Layout.fillWidth: true
                        from: 0
                        to: Math.max(1, itemData.total)
                        value: itemData.completed
                    }

                    QQC2.Label {
                        text: itemData.completed + "/" + itemData.total
                        font.pixelSize: 11
                    }
                }
            }
        }
    }

    Component {
        id: headerComponent

        Item {
            height: Kirigami.Units.gridUnit * 2

            Kirigami.Heading {
                level: 4
                text: itemData.text
                color: Kirigami.Theme.disabledTextColor
                anchors.left: parent.left
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    Component {
        id: todoComponent

        PlasmaComponents.ItemDelegate {
            id: timedTask
            height: Math.max(Kirigami.Units.gridUnit * 3, contentItem ? contentItem.implicitHeight + 10 : 0)
            width: parent ? parent.width : 300
            property var timing: root.timerInfo(itemData ? itemData.data : null)

            contentItem: RowLayout {
                spacing: 5

                Item { Layout.preferredWidth: itemData.nested ? 20 : 0 }

                // Checkbox using system colors
                QQC2.CheckBox {
                    Layout.alignment: Qt.AlignVCenter
                    checked: itemData.data.completed
                    onClicked: root.toggleTodo(itemData.data.id)
                }

                // Todo text with URL support
                QQC2.Label {
                    Layout.fillWidth: true
                    text: {
                        var title = Storage.titleWithoutEstimate(itemData.displayTitle || itemData.data.title)
                        // Convert URLs to clickable links
                        var urlPattern = /(\b(https?|ftp):\/\/[-A-Z0-9+&@#\/%?=~_|!:,.;]*[-A-Z0-9+&@#\/%=~_|])/gim
                        title = title.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
                        return title.replace(urlPattern, '<a href="$1">$1</a>')
                    }
                    textFormat: Text.RichText
                    wrapMode: Text.Wrap
                    font.strikeout: itemData.data.completed
                    color: itemData.data.completed ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.textColor
                    onLinkActivated: function(link) {
                        Qt.openUrlExternally(link)
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                }

                QQC2.ToolButton {
                    visible: itemData.nested && root.selectedProject === itemData.projectKey
                    icon.name: "go-up"
                    Layout.preferredWidth: 25
                    onClicked: root.moveTask(itemData.data.id, -1)
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Move subtask up"
                }
                QQC2.ToolButton {
                    visible: itemData.nested && root.selectedProject === itemData.projectKey
                    icon.name: "go-down"
                    Layout.preferredWidth: 25
                    onClicked: root.moveTask(itemData.data.id, 1)
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Move subtask down"
                }

                // Clicking the compact gauge starts or pauses time tracking.
                QQC2.ToolButton {
                    id: timerButton
                    visible: timedTask.timing.minutes > 0
                    Layout.preferredWidth: 91
                    Layout.preferredHeight: 42
                    onClicked: {
                        if (!itemData.data.completed) root.toggleTimer(itemData.data.id)
                    }
                    contentItem: RowLayout {
                        spacing: 3
                        Kirigami.Icon {
                            source: itemData.data.completed ? "dialog-ok" :
                                    timedTask.timing.running ? "media-playback-pause" : "media-playback-start"
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            QQC2.Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                text: itemData.data.completed ? "Done" : root.formatDuration(timedTask.timing.remaining)
                                color: itemData.data.completed ? Kirigami.Theme.disabledTextColor :
                                       root.timeColor(timedTask.timing.fraction)
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 5
                                radius: 2
                                color: Kirigami.Theme.disabledTextColor
                                opacity: 0.85
                                Rectangle {
                                    width: parent.width * (itemData.data.completed ? 0 : timedTask.timing.fraction)
                                    height: parent.height
                                    radius: 2
                                    color: root.timeColor(timedTask.timing.fraction)
                                }
                            }
                        }
                    }
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: itemData.data.completed ? "Completed" :
                        (timedTask.timing.running ? "Pause" : "Start") + " timer. Right-click for options."
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton
                        onClicked: timingMenu.open()
                    }
                    QQC2.Menu {
                        id: timingMenu
                        QQC2.MenuItem {
                            text: "Edit estimate"
                            onTriggered: root.editTaskTime(itemData.data.id,itemData.data.title)
                        }
                        QQC2.MenuItem {
                            text: "Reset timer"
                            onTriggered: root.resetTaskTime(itemData.data.id)
                        }
                        QQC2.MenuItem {
                            text: "Remove timer"
                            onTriggered: root.removeTaskTime(itemData.data.id)
                        }
                    }
                }
                QQC2.ToolButton {
                    visible: timedTask.timing.minutes === 0 && (!itemData.nested || root.selectedProject === itemData.projectKey)
                    icon.name: "appointment-new"
                    Layout.preferredWidth: 26
                    onClicked: root.editTaskTime(itemData.data.id,itemData.data.title)
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Set estimated time"
                }

                // Delete button
                PlasmaComponents.ToolButton {
                    icon.name: "edit-delete"
                    icon.width: Kirigami.Units.iconSizes.small
                    icon.height: Kirigami.Units.iconSizes.small
                    onClicked: root.deleteTodo(itemData.data.id)
                }
            }
        }
    }
}
