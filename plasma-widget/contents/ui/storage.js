// Simple localStorage-based storage for Plasma widget
.pragma library
.import QtQuick.LocalStorage 2.0 as LS

const DB_NAME = "ToDoDB"
const DB_VERSION = "1.0"
const DB_DESCRIPTION = "To Do Todos Database"
const DB_SIZE = 1000000

var nextId = 1
var db = null

function getDatabase() {
    if (db === null) {
        db = LS.LocalStorage.openDatabaseSync(DB_NAME, DB_VERSION, DB_DESCRIPTION, DB_SIZE)

        db.transaction(function(tx) {
            tx.executeSql('CREATE TABLE IF NOT EXISTS todos(id INTEGER PRIMARY KEY, title TEXT, completed INTEGER, created_at TEXT)')
            syncTables(tx)
        })
    }
    return db
}

function initDatabase(plasmoid) {
    getDatabase()
    const todos = getAllTodos(plasmoid)
    if (todos.length > 0) {
        // Find the highest ID
        var maxId = 0
        for (var i = 0; i < todos.length; i++) {
            if (todos[i].id > maxId) {
                maxId = todos[i].id
            }
        }
        nextId = maxId + 1
    }
}

function getAllTodos(plasmoid) {
    var todos = []
    var database = getDatabase()

    database.readTransaction(function(tx) {
        var rs = tx.executeSql('SELECT * FROM todos ORDER BY completed ASC, created_at DESC')
        for (var i = 0; i < rs.rows.length; i++) {
            var row = rs.rows.item(i)
            todos.push({
                id: row.id,
                title: row.title,
                completed: row.completed === 1,
                created_at: row.created_at
            })
        }
    })

    return todos
}

function saveTodos(plasmoid, todos) {
    // Not used anymore - direct DB operations
}

function addTodo(plasmoid, title) {
    var database = getDatabase()
    var todoId

    database.transaction(function(tx) {
        todoId = allocateId(tx)
        tx.executeSql('INSERT INTO todos (id, title, completed, created_at) VALUES (?, ?, ?, ?)',
                     [todoId, title, 0, new Date().toISOString()])
    })

    return todoId
}

function toggleTodo(plasmoid, id) {
    var database = getDatabase()

    database.transaction(function(tx) {
        tx.executeSql('UPDATE todos SET completed = NOT completed WHERE id = ?', [id])
        var rows = tx.executeSql("SELECT completed FROM todos WHERE id=?", [id]).rows
        if (rows.length && Number(rows.item(0).completed) === 1) {
            var timers = timerMap(tx)
            if (timers[id]) {
                pauseTimerRecord(timers[id], Date.now())
                saveTimerMap(tx,timers)
            }
        }
    })

    return true
}

function deleteTodo(plasmoid, id) {
    var database = getDatabase()

    database.transaction(function(tx) {
        tx.executeSql('DELETE FROM todos WHERE id = ?', [id])
        var timers = timerMap(tx)
        delete timers[id]
        saveTimerMap(tx,timers)
    })

    return true
}

function clearAll(plasmoid) {
    var database = getDatabase()

    database.transaction(function(tx) {
        tx.executeSql('DELETE FROM todos')
        saveTimerMap(tx,{})
    })
}

function loadSampleData(plasmoid) {
    clearAll(plasmoid)

    var database = getDatabase()
    const now = new Date()
    const yesterday = new Date(now)
    yesterday.setDate(yesterday.getDate() - 1)

    const twoDaysAgo = new Date(now)
    twoDaysAgo.setDate(twoDaysAgo.getDate() - 2)

    const lastWeek = new Date(now)
    lastWeek.setDate(lastWeek.getDate() - 7)

    const sampleTodos = [
        // Today
        { title: "Acheter du pain", completed: 0, created_at: now.toISOString() },
        { title: "Appeler le dentiste", completed: 0, created_at: now.toISOString() },
        { title: "Finir le rapport", completed: 1, created_at: now.toISOString() },
        { title: "Répondre aux emails", completed: 0, created_at: now.toISOString() },
        { title: "Visiter https://github.com/thepiou", completed: 0, created_at: now.toISOString() },

        // Yesterday
        { title: "Faire les courses", completed: 1, created_at: yesterday.toISOString() },
        { title: "Payer les factures", completed: 1, created_at: yesterday.toISOString() },
        { title: "Nettoyer la cuisine", completed: 0, created_at: yesterday.toISOString() },

        // 2 days ago
        { title: "Réunion équipe", completed: 1, created_at: twoDaysAgo.toISOString() },
        { title: "Préparer présentation", completed: 1, created_at: twoDaysAgo.toISOString() },
        { title: "Réviser le budget", completed: 0, created_at: twoDaysAgo.toISOString() },

        // Last week
        { title: "Rendez-vous médecin", completed: 1, created_at: lastWeek.toISOString() },
        { title: "Acheter cadeau anniversaire", completed: 1, created_at: lastWeek.toISOString() },
        { title: "Réparer vélo", completed: 0, created_at: lastWeek.toISOString() }
    ]

    database.transaction(function(tx) {
        for (var i = 0; i < sampleTodos.length; i++) {
            tx.executeSql('INSERT INTO todos (id, title, completed, created_at) VALUES (?, ?, ?, ?)',
                         [i + 1, sampleTodos[i].title, sampleTodos[i].completed, sampleTodos[i].created_at])
        }
    })

    nextId = sampleTodos.length + 1
}

// Synchronization metadata and a reversible snapshot of the last change.
function syncTables(tx) {
    tx.executeSql("CREATE TABLE IF NOT EXISTS todo_sync_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
    tx.executeSql("CREATE TABLE IF NOT EXISTS todo_sync_backup (id INTEGER PRIMARY KEY, snapshot TEXT NOT NULL)")
}

function syncMeta(tx, key, fallback) {
    var rows = tx.executeSql("SELECT value FROM todo_sync_meta WHERE key = ?", [key]).rows
    return rows.length ? rows.item(0).value : fallback
}

function setSyncMeta(tx, key, value) {
    tx.executeSql("INSERT OR REPLACE INTO todo_sync_meta (key, value) VALUES (?, ?)", [key, String(value)])
}

function readSyncState(tx) {
    var rows = tx.executeSql("SELECT * FROM todos ORDER BY id ASC").rows
    var tasks = []
    for (var i = 0; i < rows.length; i++) {
        var row = rows.item(i)
        tasks.push({id: row.id, title: row.title, completed: Number(row.completed) === 1, created_at: row.created_at})
    }
    return {tasks: tasks, projects: JSON.parse(syncMeta(tx, "projects", "{}")),
            context: JSON.parse(syncMeta(tx, "context", '{"name":"","description":""}')),
            project_details: JSON.parse(syncMeta(tx, "project_details", "{}")),
            task_timers: timerMap(tx)}
}

function getProjectNames() {
    var names = {}
    getDatabase().readTransaction(function(tx) {
        names = JSON.parse(syncMeta(tx, "projects", "{}"))
    })
    return names
}

function allocateId(tx) {
    var highest = Number(tx.executeSql("SELECT COALESCE(MAX(id), 0) AS max_id FROM todos").rows.item(0).max_id)
    var candidate = Math.max(highest + 1, Number(syncMeta(tx, "next_id", "1")), nextId)
    setSyncMeta(tx, "next_id", candidate + 1)
    return candidate
}

function exportSync(defaultProjects) {
    var out
    getDatabase().readTransaction(function(tx) {
        var state = readSyncState(tx)
        out = {version: 1, exported_at: new Date().toISOString(), total: state.tasks.length,
               workflow: exportInstructions(),
               context: state.context, projects: Object.assign({}, defaultProjects, state.projects),
               project_details: state.project_details,
               task_timers: pauseEveryTimer(state.task_timers,Date.now()), tasks: state.tasks}
    })
    return JSON.stringify(out, null, 2)
}

// This template is generated without reading the database or exposing any existing plan.
function exportAiTemplate() {
    var instructions = exportInstructions()
    instructions.purpose = "Blank TaskForge planning template. Create a new structured plan from the user's raw task list and goals."
    instructions.default_action = "If the user supplies tasks, organize them into projects and actionable subtasks. If the user supplies no tasks, ask for their raw list, goals, constraints and priorities."
    instructions.new_plan = "Return the entire populated JSON, set plan_kind to new (not template), keep version 1 and set total to tasks.length. Set all task IDs to null and completed to false. Keep task_timers empty. Do not include example tasks unless the user asks for them. The new plan replaces the previous tasks, projects and context when the user applies Sync."
    instructions.organize = "Group related tasks into meaningful projects, break large tasks into actionable subtasks, order them by dependencies and importance. Assign realistic approximate durations when useful, and use P0 urgent, P1 high, P2 medium, P3 low. Do not make up user goals or mark tasks complete. Ask questions if essential; otherwise state assumptions briefly."
    instructions.task_ids = "All tasks in a newly created plan must use id:null. TaskForge assigns actual IDs when imported."
    instructions.response = "Provide a complete valid JSON file if supported; otherwise return one complete copyable JSON code block. Include a short summary of your assumptions and the task count. Preserve the user's language. Remove the blank template marker by setting plan_kind to new."
    instructions.example = {projects:{"01":"Website"}, project_details:{"01":{description:"Publish a simple portfolio.", priority:1, order:1}}, tasks:[{id:null,title:"[P1] 01.01 — Draft homepage — 30 min",completed:false,created_at:null}]}
    return JSON.stringify({version:1, plan_kind:"template", total:0, workflow:instructions,
                           context:{name:"",description:""}, projects:{}, project_details:{},
                           task_timers:{}, tasks:[]},null,2)
}

function buildSyncPlan(raw, state) {
    var input
    try { input = JSON.parse(raw) } catch (e) { throw new Error("Invalid JSON. Paste the complete export.") }
    if (!input || input.version !== 1 || !Array.isArray(input.tasks))
        throw new Error("Expected version 1 and a tasks array.")
    if (input.total !== undefined && input.total !== input.tasks.length)
        throw new Error("The total does not match the number of tasks.")
    if (input.plan_kind === "template")
        throw new Error("This is a blank AI template. Ask an assistant to create a plan before importing it.")
    var newPlan = input.plan_kind === "new"
    if (newPlan && (input.total !== input.tasks.length || input.tasks.length === 0 ||
                    input.projects === undefined || input.project_details === undefined || input.context === undefined))
        throw new Error("A new plan must contain tasks, a matching total, projects, project_details and context.")
    var names = newPlan ? {} : Object.assign({}, state.projects)
    if (input.projects !== undefined) {
        if (!input.projects || typeof input.projects !== "object" || Array.isArray(input.projects))
            throw new Error("Invalid project names.")
        Object.keys(input.projects).forEach(function(key) {
            var name = input.projects[key]
            if (!/^\d+$/.test(key) || typeof name !== "string" || !name.trim())
                throw new Error("Invalid project: " + key)
            names[key] = name.trim()
        })
    }
    var context = input.context === undefined ? state.context : contextValue(input.context)
    var details = newPlan ? {} : Object.assign({}, state.project_details)
    if (input.project_details !== undefined) {
        if (!input.project_details || typeof input.project_details !== "object" || Array.isArray(input.project_details))
            throw new Error("Invalid project details.")
        Object.keys(input.project_details).forEach(function(key) {
            if (!/^\d+$/.test(key)) throw new Error("Invalid project ID: " + key)
            var detail = projectDetail(input.project_details[key])
            if (detail.order === undefined && details[key] && details[key].order !== undefined)
                detail.order = details[key].order
            details[key] = detail
        })
    }
    var metaChanged = JSON.stringify(context) !== JSON.stringify(state.context) ||
                      JSON.stringify(details) !== JSON.stringify(state.project_details) ||
                      JSON.stringify(names) !== JSON.stringify(state.projects)
    var old = Object.create(null)
    var mentioned = Object.create(null)
    var retained = Object.create(null)
    state.tasks.forEach(function(t) { old[t.id] = t })
    var result = []
    var added = 0, changed = 0, completed = 0, omitted = 0, unchanged = 0
    input.tasks.forEach(function(t, i) {
        if (!t || typeof t.title !== "string" || !t.title.trim())
            throw new Error("Task " + (i + 1) + " has no title.")
        if (t.completed !== undefined && typeof t.completed !== "boolean")
            throw new Error("Invalid completed flag on task " + (i + 1))
        var existing = null
        if (newPlan && (t.id !== null || t.completed === true))
            throw new Error("New plans must use id:null and contain only pending tasks.")
        if (t.id !== null && t.id !== undefined) {
            if (typeof t.id !== "number" || t.id <= 0 || Math.floor(t.id) !== t.id || !old[t.id])
                throw new Error("Unknown task ID " + t.id + ". Use null for new tasks.")
            if (mentioned[t.id]) throw new Error("Duplicate task ID " + t.id)
            mentioned[t.id] = true
            existing = old[t.id]
        }
        if (t.completed === true || (existing && existing.completed)) return
        if (existing) {
            retained[t.id] = true
            if (t.title.trim() !== existing.title) changed++
            else unchanged++
        } else added++
        result.push({id: existing ? existing.id : null, title: t.title.trim(),
                     completed: false, created_at: existing ? existing.created_at : null})
    })
    if (newPlan && result.length === 0)
        throw new Error("A new plan must contain at least one pending task.")
    state.tasks.forEach(function(t) {
        if (retained[t.id]) return
        var incomingCompleted = input.tasks.some(function(x) { return x.id === t.id && x.completed === true })
        if (t.completed || incomingCompleted) completed++
        else omitted++
    })
    return {before: JSON.stringify(state), tasks: result, projects: names,
            context: context, project_details: details, metaChanged: metaChanged, newPlan: newPlan,
            added: added, changed: changed, unchanged: unchanged, completed: completed, omitted: omitted}
}

function previewSync(raw) {
    var plan
    getDatabase().readTransaction(function(tx) {
        plan = buildSyncPlan(raw, readSyncState(tx))
    })
    return plan
}

function backupSync(tx, state) {
    var snapshot = Object.assign({},state)
    snapshot.task_timers = pauseEveryTimer(state.task_timers,Date.now())
    tx.executeSql("INSERT OR REPLACE INTO todo_sync_backup (id, snapshot) VALUES (1, ?)", [JSON.stringify(snapshot)])
}

function applySync(plan) {
    getDatabase().transaction(function(tx) {
        var state = readSyncState(tx)
        if (JSON.stringify(state) !== plan.before)
            throw new Error("Tasks changed after preview. Preview again.")
        backupSync(tx, state)
        // Allocate new IDs before deleting any old rows.
        var highest = Number(tx.executeSql("SELECT COALESCE(MAX(id), 0) AS max_id FROM todos").rows.item(0).max_id)
        var first = Math.max(highest + 1, Number(syncMeta(tx, "next_id", "1")), nextId)
        var next = first
        var now = new Date().toISOString()
        tx.executeSql("DELETE FROM todos")
        plan.tasks.forEach(function(t) {
            var id = t.id === null ? next++ : t.id
            tx.executeSql("INSERT INTO todos (id, title, completed, created_at) VALUES (?, ?, ?, ?)",
                          [id, t.title, 0, t.created_at || now])
        })
        setSyncMeta(tx, "next_id", next)
        setSyncMeta(tx, "projects", JSON.stringify(plan.projects))
        setSyncMeta(tx, "context", JSON.stringify(plan.context))
        setSyncMeta(tx, "project_details", JSON.stringify(plan.project_details))
        saveTimerMap(tx,filterTimers(state.task_timers,plan.tasks,false,Date.now()))
    })
}

function restoreSyncBackup() {
    getDatabase().transaction(function(tx) {
        var rows = tx.executeSql("SELECT snapshot FROM todo_sync_backup WHERE id = 1").rows
        if (!rows.length) throw new Error("No sync backup exists yet.")
        var backup = JSON.parse(rows.item(0).snapshot)
        var current = readSyncState(tx)
        // Swap snapshots, so a mistaken restore can itself be undone.
        backupSync(tx, current)
        tx.executeSql("DELETE FROM todos")
        backup.tasks.forEach(function(t) {
            tx.executeSql("INSERT INTO todos (id, title, completed, created_at) VALUES (?, ?, ?, ?)",
                          [t.id, t.title, t.completed ? 1 : 0, t.created_at])
        })
        setSyncMeta(tx, "projects", JSON.stringify(backup.projects))
        // Backups from the previous version did not include context.
        if (backup.context !== undefined)
            setSyncMeta(tx, "context", JSON.stringify(backup.context))
        if (backup.project_details !== undefined)
            setSyncMeta(tx, "project_details", JSON.stringify(backup.project_details))
        saveTimerMap(tx,filterTimers(backup.task_timers || current.task_timers,backup.tasks,true,Date.now()))
        var highest = Number(tx.executeSql("SELECT COALESCE(MAX(id), 0) AS max_id FROM todos").rows.item(0).max_id)
        setSyncMeta(tx, "next_id", Math.max(highest + 1, Number(syncMeta(tx, "next_id", "1")), nextId))
    })
}

function contextValue(value) {
    if (!value || typeof value.name !== "string" || typeof value.description !== "string" ||
        value.name.length > 200 || value.description.length > 20000)
        throw new Error("Context must contain a name and description.")
    return {name: value.name.trim(), description: value.description.trim()}
}

function projectDetail(value) {
    if (!value || typeof value.description !== "string" || value.description.length > 20000 ||
        typeof value.priority !== "number" || value.priority % 1 !== 0 || value.priority < 0 || value.priority > 3)
        throw new Error("Project details require a description and priority 0-3.")
    var result = {description: value.description.trim(), priority: value.priority}
    if (value.order !== undefined) {
        if (typeof value.order !== "number" || value.order % 1 !== 0 || value.order < 1)
            throw new Error("Invalid project order.")
        result.order = value.order
    }
    return result
}

function getContextData() {
    var data
    getDatabase().readTransaction(function(tx) {
        data = {context: JSON.parse(syncMeta(tx, "context", '{"name":"","description":""}')),
                details: JSON.parse(syncMeta(tx, "project_details", "{}")),
                timers: timerMap(tx)}
    })
    return data
}

function saveContext(name, description) {
    var context = contextValue({name: name, description: description})
    getDatabase().transaction(function(tx) {
        setSyncMeta(tx, "context", JSON.stringify(context))
    })
}

function saveProject(key, name, description, priority, defaults) {
    name = name.trim()
    if (!name || name.length > 200) throw new Error("Enter a project name (max 200 characters).")
    var detail = projectDetail({description: description, priority: priority})
    getDatabase().transaction(function(tx) {
        var state = readSyncState(tx)
        var names = Object.assign({}, defaults, state.projects)
        var details = state.project_details
        state.tasks.forEach(function(t) {
            var m = t.title.match(/^\[P[0-3]\]\s+(\d+)\.(\d+)\s*[—-]/)
            if (m && !names[m[1]]) names[m[1]] = "Project " + m[1]
        })
        if (!key) {
            var max = 0
            Object.keys(names).concat(Object.keys(details)).forEach(function(k) { max = Math.max(max, Number(k)) })
            key = String(max + 1)
            if (key.length < 2) key = "0" + key
        } else if (!/^\d+$/.test(key) || (!names[key] && !details[key])) {
            throw new Error("Project not found. Reopen the editor.")
        }
        state.projects[key] = name
        if (details[key] && details[key].order !== undefined) detail.order = details[key].order
        details[key] = detail
        // Only an explicit change of the displayed folder priority rewrites subtasks.
        var previousPriority = 3
        var hasTasks = false
        state.tasks.forEach(function(t) {
            var m = t.title.match(/^\[P([0-3])\]\s+(\d+)\.(\d+)\s*[—-]/)
            if (m && m[2] === key) {
                hasTasks = true
                previousPriority = Math.min(previousPriority, Number(m[1]))
            }
        })
        if (hasTasks && previousPriority !== priority) state.tasks.forEach(function(t) {
            var m = t.title.match(/^\[P([0-3])\]\s+(\d+)\.(\d+)\s*[—-]/)
            if (m && m[2] === key && Number(m[1]) !== priority)
                tx.executeSql("UPDATE todos SET title = ? WHERE id = ?",
                    [t.title.replace(/^\[P[0-3]\]/, "[P" + priority + "]"), t.id])
        })
        setSyncMeta(tx, "projects", JSON.stringify(state.projects))
        setSyncMeta(tx, "project_details", JSON.stringify(details))
    })
    return key
}

function exportInstructions() {
    return {
        purpose: "This is a portable planning snapshot from a KDE Plasma task widget. Its context is supplied by the user, not by the widget author.",
        default_action: "If shared without a request, acknowledge it, summarize progress and ask what the user wants to update. Do not assume tasks have been completed.",
        sync: "Return a complete JSON object with version 1, total equal to tasks.length, projects, context, project_details and tasks. Sync replaces the active list, not appends to it.",
        task_ids: "Keep the numeric id of every existing pending task. New tasks must use id:null. Never invent existing IDs. Omit completed tasks from the revised list; do not resurrect them. Do not omit pending tasks without explicit permission.",
        hierarchy: "Grouped titles use [P0] 01.01 — Task — time estimate. P0 urgent, P1 high, P2 medium, P3 low. The first number identifies the project and the second sets task order. Preserve leading zeroes. Standalone tasks are allowed.",
        metadata: "projects maps project IDs to names. project_details maps IDs to {description, priority} (integer 0-3). context has name and description for the overall plan. Keep these unless the user asks to update them. To create a project, use a new unused numeric string ID and matching task prefixes. For project priority changes, update both project_details and its task title prefixes. Preserve optional project_details.order, which orders folders within a priority. Subtask order is encoded in the second number in each title.",
        timing: "Task estimates are encoded at the end of the title, e.g. — 15 min. task_timers is a snapshot of elapsed work time. Preserve it; the widget keeps local timer history for existing IDs and does not overwrite it with stale imports.",
        response: "When asked to revise tasks, return the full updated JSON in a copyable code block, keeping unchanged pending tasks and summarizing changes. Keep the user-supplied language and time estimates. Never infer completion just from the original conversation being unavailable."
    }
}

function taskParts(t) {
    return t.title.match(/^\[P([0-3])\]\s+(\d+)\.(\d+)\s*[—-]\s*(.*)$/)
}

function folderTasks(state, key) {
    var list = []
    state.tasks.forEach(function(t) {
        var m = taskParts(t)
        if (m && m[2] === key) list.push({task:t, priority:Number(m[1]), order:Number(m[3]), label:m[4]})
    })
    list.sort(function(a,b) { return a.order-b.order || a.task.id-b.task.id })
    return list
}

function orderNumber(value) {
    return value < 10 ? "0" + value : String(value)
}

function addProjectTodo(key, title) {
    title = title.trim()
    if (!/^\d+$/.test(key) || !title) throw new Error("Enter a subtask name.")
    var id
    getDatabase().transaction(function(tx) {
        var state = readSyncState(tx)
        var tasks = folderTasks(state, key)
        if (!tasks.length && !state.project_details[key] && !state.projects[key])
            throw new Error("Project no longer exists.")
        var priority = tasks.length ? 3 : (state.project_details[key] ? state.project_details[key].priority : 2)
        var next = 1
        tasks.forEach(function(t) { priority = Math.min(priority,t.priority); next = Math.max(next,t.order+1) })
        id = allocateId(tx)
        var fullTitle = "[P" + priority + "] " + key + "." + orderNumber(next) + " — " + title
        tx.executeSql("INSERT INTO todos (id,title,completed,created_at) VALUES (?,?,?,?)",
                      [id,fullTitle,0,new Date().toISOString()])
    })
    return id
}

function moveSubtask(id, direction, filter) {
    getDatabase().transaction(function(tx) {
        var state = readSyncState(tx)
        var target = state.tasks.filter(function(t) { return t.id === id })[0]
        var match = target ? taskParts(target) : null
        if (!match) return
        var key = match[2], list = folderTasks(state,key)
        var index = -1
        for (var i=0;i<list.length;i++) if (list[i].task.id === id) index=i
        if (index < 0) return
        var step = direction < 0 ? -1 : 1
        var other = index + step
        while (other >= 0 && other < list.length &&
               ((filter === "active" && list[other].task.completed) ||
                (filter === "completed" && !list[other].task.completed))) other += step
        if (other < 0 || other >= list.length) return
        var swap = list[index]; list[index]=list[other]; list[other]=swap
        list.forEach(function(t,i) {
            var title = "[P"+t.priority+"] "+key+"."+orderNumber(i+1)+" — "+t.label
            if (title !== t.task.title) tx.executeSql("UPDATE todos SET title=? WHERE id=?", [title,t.task.id])
        })
    })
}

function folderOrder(details, key) {
    return details[key] && typeof details[key].order === "number" ? details[key].order : Number(key)
}

function moveProject(key, direction) {
    getDatabase().transaction(function(tx) {
        var state = readSyncState(tx)
        var details = state.project_details
        var priorities = {}
        state.tasks.forEach(function(t) {
            var m=taskParts(t)
            if (m) priorities[m[2]]=priorities[m[2]]===undefined ? Number(m[1]) : Math.min(priorities[m[2]],Number(m[1]))
        })
        Object.keys(details).forEach(function(k) {
            if (priorities[k]===undefined) priorities[k]=details[k].priority
        })
        if (priorities[key]===undefined) return
        var keys=Object.keys(priorities).filter(function(k){return priorities[k]===priorities[key]})
        keys.sort(function(a,b){return folderOrder(details,a)-folderOrder(details,b)||Number(a)-Number(b)})
        var index=keys.indexOf(key), other=index+(direction<0?-1:1)
        if (index<0 || other<0 || other>=keys.length) return
        var swap=keys[index];keys[index]=keys[other];keys[other]=swap
        keys.forEach(function(k,i){
            var d=details[k] || {description:"",priority:priorities[k]}
            d.order=i+1
            details[k]=d
        })
        setSyncMeta(tx,"project_details",JSON.stringify(details))
    })
}

// Estimates remain in the exported task title for backwards compatibility.
function estimateMatch(title) {
    return String(title).match(/\s+[—–-]\s+(\d+(?:[.,]\d+)?)(?:\s*[–-]\s*(\d+(?:[.,]\d+)?))?\s*(minutes?|mins?|m|hours?|hrs?|h)(?:\s+per\s+batch)?\s*$/i)
}

function estimateMinutes(title) {
    var m = estimateMatch(title)
    if (!m) return 0
    // If an old task has a range, use its upper estimate as the budget.
    var n = Number((m[2] || m[1]).replace(",", "."))
    return Math.max(0, Math.round(n * (/^h/i.test(m[3]) ? 60 : 1)))
}

function titleWithoutEstimate(title) {
    return String(title).replace(/\s+[—–-]\s+(\d+(?:[.,]\d+)?)(?:\s*[–-]\s*(\d+(?:[.,]\d+)?))?\s*(minutes?|mins?|m|hours?|hrs?|h)(?:\s+per\s+batch)?\s*$/i, "").trim()
}

function titleWithEstimate(title, minutes) {
    title = title.trim()
    if (minutes === undefined || minutes === null || String(minutes).trim() === "") return title
    var n = Number(minutes)
    if (!isFinite(n) || n < 1 || n > 100000 || Math.floor(n) !== n)
        throw new Error("Enter an estimate from 1 to 100000 minutes.")
    var base = titleWithoutEstimate(title)
    if (!base) throw new Error("Enter a task name.")
    return base + " — " + n + " min"
}

function timerMap(tx) {
    return JSON.parse(syncMeta(tx,"task_timers","{}"))
}

function saveTimerMap(tx, timers) {
    setSyncMeta(tx,"task_timers",JSON.stringify(timers))
}

function timerElapsed(record, now) {
    if (!record) return 0
    var elapsed = Math.max(0, Number(record.elapsed_ms) || 0)
    if (record.started_at !== null && record.started_at !== undefined)
        elapsed += Math.max(0, now - Number(record.started_at))
    return elapsed
}

function pauseTimerRecord(record, now) {
    if (record && record.started_at !== null && record.started_at !== undefined) {
        record.elapsed_ms = timerElapsed(record,now)
        record.started_at = null
    }
}

function pauseEveryTimer(timers, now) {
    var result = {}
    Object.keys(timers || {}).forEach(function(id) {
        var r = timers[id]
        result[id] = {elapsed_ms: timerElapsed(r,now), started_at:null}
        if (r.alarm_budget_ms !== undefined) result[id].alarm_budget_ms = r.alarm_budget_ms
    })
    return result
}

function filterTimers(timers, tasks, pause, now) {
    var result = {}
    tasks.forEach(function(t) {
        if (t.id !== null && timers[t.id]) {
            var old=timers[t.id]
            var r={elapsed_ms:Number(old.elapsed_ms)||0,started_at:old.started_at===undefined?null:old.started_at}
            if (old.alarm_budget_ms !== undefined) r.alarm_budget_ms = old.alarm_budget_ms
            if (pause || t.completed || !estimateMinutes(t.title)) pauseTimerRecord(r,now)
            result[t.id]=r
        }
    })
    return result
}

function toggleTaskTimer(id) {
    getDatabase().transaction(function(tx) {
        var rows = tx.executeSql("SELECT * FROM todos WHERE id=?", [id]).rows
        if (!rows.length) return
        var task = rows.item(0)
        if (Number(task.completed)===1 || !estimateMinutes(task.title))
            throw new Error("This task needs an estimate and must be incomplete.")
        var timers=timerMap(tx), now=Date.now()
        var record=timers[id] || {elapsed_ms:0,started_at:null}
        var wasRunning=record.started_at!==null && record.started_at!==undefined
        // Only one running timer: switching tasks pauses the previous timer.
        Object.keys(timers).forEach(function(key){pauseTimerRecord(timers[key],now)})
        if (!wasRunning) record.started_at=now
        timers[id]=record
        saveTimerMap(tx,timers)
    })
}

function resetTaskTimer(id) {
    getDatabase().transaction(function(tx){
        var timers=timerMap(tx)
        delete timers[id]
        saveTimerMap(tx,timers)
    })
}

function updateTaskEstimate(id, minutes) {
    getDatabase().transaction(function(tx) {
        var rows=tx.executeSql("SELECT * FROM todos WHERE id=?", [id]).rows
        if (!rows.length) throw new Error("Task no longer exists.")
        var title=rows.item(0).title
        var value=String(minutes).trim()
        var updated=value ? titleWithEstimate(title,value) : titleWithoutEstimate(title)
        tx.executeSql("UPDATE todos SET title=? WHERE id=?", [updated,id])
        var timers=timerMap(tx)
        if (timers[id] && estimateMinutes(title) !== estimateMinutes(updated)) {
            delete timers[id].alarm_budget_ms
            if (!value) pauseTimerRecord(timers[id],Date.now())
            saveTimerMap(tx,timers)
        }
    })
}


function removeTaskTimer(id) {
    getDatabase().transaction(function(tx) {
        var rows=tx.executeSql("SELECT * FROM todos WHERE id=?", [id]).rows
        if (!rows.length) throw new Error("Task no longer exists.")
        var title=titleWithoutEstimate(rows.item(0).title)
        tx.executeSql("UPDATE todos SET title=? WHERE id=?", [title,id])
        var timers=timerMap(tx)
        delete timers[id]
        saveTimerMap(tx,timers)
    })
}

// Claim an alarm once, transactionally, even if several widget instances are active.
function claimTimerAlarm(id) {
    var alarm = null
    getDatabase().transaction(function(tx) {
        var rows = tx.executeSql("SELECT * FROM todos WHERE id=?", [id]).rows
        if (!rows.length) return
        var task = rows.item(0)
        var timers = timerMap(tx), rec = timers[id], budget = estimateMinutes(task.title) * 60000
        if (Number(task.completed) === 1 || !rec || rec.started_at === null || rec.started_at === undefined ||
            !budget || timerElapsed(rec,Date.now()) < budget || rec.alarm_budget_ms === budget) return
        rec.alarm_budget_ms = budget
        saveTimerMap(tx,timers)
        var parts = taskParts(task)
        alarm = {id:id, title:titleWithoutEstimate(parts ? parts[4] : task.title), minutes:budget/60000}
    })
    return alarm
}

function pauseTaskTimer(id) {
    getDatabase().transaction(function(tx) {
        var timers=timerMap(tx)
        if (timers[id]) {
            pauseTimerRecord(timers[id],Date.now())
            saveTimerMap(tx,timers)
        }
    })
}
