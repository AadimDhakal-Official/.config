import QtQuick
import Quickshell
import Quickshell.Io

// Pick any number of packages to install or remove, then press Apply.
// Apply opens your terminal (shell.terminal, same as the Updates page) with one pacman command,
// so sudo asks for your password there. The control center closes while the terminal is open.
Item {
    id: page

    property var shell

    property string mode: "search"        // "search" or "installed"
    property bool busy: false             // the terminal is open
    property string message: ""           // result of the last Apply
    property bool messageBad: false
    property string info: ""              // search status ("12 packages")
    property bool searchAgain: false
    property bool skipDesc: false
    property bool capped: false
    property string source: "repo"      // "repo" (official repositories) or "aur"
    property bool noYay: false
    property var installedAll: []

    // what is waiting to be applied: { "neovim": "install", "htop": "remove" }
    property var queue: ({})
    property int installCount: 0
    property int removeCount: 0
    readonly property int queued: installCount + removeCount

    property var appliedInstall: []
    property var appliedRemove: []
    property var installedNow: []

    readonly property int maxResults: 40

    ListModel { id: results }

    // ---------- the queue ----------

    function setQueue(q) {
        var i = 0
        var r = 0
        for (var k in q) {
            if (q[k] === "remove") r++
            else i++
        }
        queue = q
        installCount = i
        removeCount = r
    }

    function toggle(name, installed, repo) {
        if (!/^[A-Za-z0-9@._+-]+$/.test(name))
            return
        var q = Object.assign({}, queue)
        if (q[name] !== undefined)
            delete q[name]
        else
            q[name] = installed ? "remove" : (repo === "aur" ? "aur" : "install")
        setQueue(q)
        message = ""
    }

    function summary() {
        var parts = []
        if (installCount > 0) parts.push(installCount + " to install")
        if (removeCount > 0) parts.push(removeCount + " to remove")
        return parts.join(", ")
    }

    function queueNames() {
        var names = []
        for (var k in queue) names.push(k)
        return names.join(", ")
    }

    // ---------- search ----------

    function escapeRegex(text) {
        return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
    }

    function userSearch() {
        message = ""
        runSearch()
    }

    function runSearch() {
        if (mode !== "search")
            return
        if (searchProc.running) {
            searchAgain = true
            return
        }

        results.clear()
        skipDesc = false
        capped = false
        noYay = false

        var q = searchInput.text.trim()
        if (q.length < 2) {
            info = q.length === 0 ? "" : "Type at least 2 letters"
            return
        }

        if (source === "aur") {
            // yay would read a leading dash as an option, so it is dropped
            var term = escapeRegex(q).replace(/^-+/, "")
            if (term.length < 2) {
                info = "Type at least 2 letters"
                return
            }
            info = "Searching the AUR..."
            searchProc.command = ["sh", "-c",
                'command -v yay >/dev/null 2>&1 || { echo NOYAY; exit 0; }; ' +
                'LC_ALL=C yay -Ssa "$1" 2>/dev/null | head -n 300', "sh", term]
        } else {
            info = "Searching..."
            searchProc.command = ["sh", "-c", 'pacman -Ss -- "$1" 2>/dev/null | head -n 300', "sh", escapeRegex(q)]
        }
        searchProc.running = true
    }

    // pacman -Ss prints "repo/name version [installed]" and then an indented description
    function parseSearchLine(line) {
        if (line === "NOYAY") {
            noYay = true
            return
        }

        if (line.length === 0)
            return

        if (line.charAt(0) === " ") {
            if (!skipDesc && results.count > 0)
                results.setProperty(results.count - 1, "desc", line.trim())
            return
        }

        if (results.count >= maxResults) {
            capped = true
            skipDesc = true
            return
        }

        var m = line.match(/^([^\/\s]+)\/(\S+)\s+(\S+)(.*)$/)
        if (!m)
            return

        // AUR mode: ignore any official repository lines (and their descriptions)
        if (source === "aur" && m[1] !== "aur") {
            skipDesc = true
            return
        }

        // yay prints "(+votes popularity)" and "(Installed)"; pacman prints "[installed]"
        var votes = m[4].match(/\(\+(\d+)\s/)

        skipDesc = false
        results.append({
            repo: m[1],
            name: m[2],
            version: m[3],
            installed: m[4].indexOf("[installed") >= 0 || m[4].indexOf("(Installed") >= 0,
            extra: votes ? "+" + votes[1] + " votes" : "",
            desc: ""
        })
    }

    Process {
        id: searchProc
        stdout: SplitParser { onRead: line => page.parseSearchLine(line) }
        onExited: {
            if (page.searchAgain) {
                page.searchAgain = false
                page.runSearch()
                return
            }
            if (page.noYay)
                page.info = "yay is not installed (it is needed to search the AUR)"
            else if (results.count === 0)
                page.info = "Nothing found"
            else if (page.capped)
                page.info = "Showing the first " + page.maxResults + " matches. Try a more specific search."
            else
                page.info = results.count + (results.count === 1 ? " package" : " packages")
        }
    }

    // ---------- installed list ----------

    function loadInstalled() {
        if (installedProc.running)
            return
        installedAll = []
        info = "Loading..."
        installedProc.running = true
    }

    function applyFilter() {
        results.clear()
        var f = searchInput.text.trim().toLowerCase()
        for (var i = 0; i < installedAll.length; i++) {
            var p = installedAll[i]
            if (f === "" || p.name.toLowerCase().indexOf(f) >= 0)
                results.append({ repo: "local", name: p.name, version: p.version, installed: true, extra: "", desc: "" })
        }
        info = ""
    }

    Process {
        id: installedProc
        command: ["pacman", "-Qe"]
        stdout: SplitParser {
            onRead: line => {
                var parts = line.trim().split(" ")
                if (parts.length >= 2)
                    page.installedAll.push({ name: parts[0], version: parts[1] })
            }
        }
        onExited: page.applyFilter()
    }

    function setMode(m) {
        mode = m
        message = ""
        searchInput.text = ""
        results.clear()
        info = ""
        if (m === "installed")
            loadInstalled()
    }

    function setSource(s) {
        if (source === s)
            return
        source = s
        message = ""
        runSearch()
    }

    function refresh() {
        if (mode === "installed")
            loadInstalled()
        else
            runSearch()
    }

    // ---------- apply: one terminal, one pacman command per kind ----------

    function apply() {
        if (busy || queued === 0)
            return

        var ins = []
        var aur = []
        var rem = []
        for (var k in queue) {
            if (queue[k] === "install") ins.push(k)
            else if (queue[k] === "aur") aur.push(k)
            else rem.push(k)
        }
        appliedInstall = ins.concat(aur)
        appliedRemove = rem

        var cmds = []
        if (ins.length > 0) cmds.push("sudo pacman -S --needed " + ins.join(" "))
        if (aur.length > 0) cmds.push("yay -S --needed " + aur.join(" "))
        if (rem.length > 0) cmds.push("sudo pacman -Rs " + rem.join(" "))

        // pacman asks its own "Proceed?" question, so you see exactly what will change
        var script = cmds.join("; ") + '; echo; printf "Press Enter to close... "; read _'

        busy = true
        messageBad = false
        message = "Waiting for the terminal..."
        setQueue({})

        actionProc.command = [shell.terminal, "-e", "sh", "-c", script]
        actionProc.running = true
        shell.openPanel = ""                  // get out of the way
    }

    Process {
        id: actionProc
        onExited: page.checkResult()
    }

    // the terminal closed: ask pacman what is installed now and compare with what was wanted
    function checkResult() {
        busy = false
        installedNow = []
        verifyProc.command = ["sh", "-c", 'pacman -Qq "$@" 2>/dev/null', "sh"].concat(appliedInstall, appliedRemove)
        verifyProc.running = true
    }

    Process {
        id: verifyProc
        stdout: SplitParser { onRead: line => page.installedNow.push(line.trim()) }
        onExited: {
            var have = {}
            for (var i = 0; i < page.installedNow.length; i++)
                have[page.installedNow[i]] = true

            var okInstall = page.appliedInstall.filter(n => have[n] === true).length
            var okRemove = page.appliedRemove.filter(n => have[n] !== true).length
            var wanted = page.appliedInstall.length + page.appliedRemove.length

            var parts = []
            if (page.appliedInstall.length > 0)
                parts.push("installed " + okInstall + " of " + page.appliedInstall.length)
            if (page.appliedRemove.length > 0)
                parts.push("removed " + okRemove + " of " + page.appliedRemove.length)

            var text = parts.join(", ")
            page.messageBad = okInstall + okRemove < wanted
            page.message = text.charAt(0).toUpperCase() + text.slice(1)
                         + (page.messageBad ? "  (something was cancelled or failed)" : "")
            page.refresh()
        }
    }

    onVisibleChanged: {
        if (visible)
            searchInput.forceActiveFocus()
    }

    // ---------- layout ----------

    Row {
        id: top
        spacing: 8
        height: 36

        Btn {
            width: 84
            height: 36
            label: "Search"
            active: page.mode === "search"
            onClicked: page.setMode("search")
        }

        Btn {
            width: 96
            height: 36
            label: "Installed"
            active: page.mode === "installed"
            onClicked: page.setMode("installed")
        }

        Rectangle {
            width: page.width - 84 - 96 - 16
            height: 36
            radius: 8
            color: Theme.surface
            border.color: searchInput.activeFocus ? Theme.red : Theme.line
            border.width: 1

            TextInput {
                id: searchInput
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Theme.paper
                selectionColor: Theme.redDim
                font.family: Theme.mono
                font.pixelSize: 13

                onTextChanged: {
                    if (page.mode === "search") debounce.restart()
                    else page.applyFilter()
                }
                onAccepted: if (page.mode === "search") page.userSearch()

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text.length === 0
                    text: page.mode === "search" ? "Search packages, e.g. neovim" : "Filter your installed packages"
                    color: Theme.dim
                    font.family: Theme.ui
                    font.pixelSize: 13
                }
            }
        }
    }

    Timer {
        id: debounce
        interval: 450
        onTriggered: page.userSearch()
    }

    // where to search: the official repositories or the AUR
    Row {
        visible: page.mode === "search"
        x: page.width - width
        y: top.height + 5
        spacing: 6

        Btn {
            width: 84
            height: 26
            label: "Official"
            active: page.source === "repo"
            onClicked: page.setSource("repo")
        }

        Btn {
            width: 64
            height: 26
            label: "AUR"
            active: page.source === "aur"
            onClicked: page.setSource("aur")
        }
    }

    Text {
        y: top.height + 10
        width: page.width - (page.mode === "search" ? 170 : 0)
        elide: Text.ElideRight
        text: page.message !== "" ? page.message : page.info
        color: page.messageBad ? Theme.amber : Theme.grey
        font.family: Theme.ui
        font.pixelSize: 12
    }

    ListView {
        id: list
        y: top.height + 36
        width: page.width
        height: page.height - y - (page.queued > 0 ? 68 : 0)
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        model: results

        delegate: Rectangle {
            id: row
            required property string repo
            required property string name
            required property string version
            required property bool installed
            required property string extra
            required property string desc

            readonly property bool isQueued: page.queue[name] !== undefined

            width: ListView.view.width
            height: 58
            radius: 10
            color: isQueued ? Theme.redWash : Theme.surface
            border.color: isQueued ? Theme.redDim : Theme.line
            border.width: 1

            Column {
                x: 14
                width: parent.width - 14 - 110 - 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Row {
                    spacing: 8

                    Text {
                        id: nameText
                        text: row.name
                        color: Theme.paper
                        font.family: Theme.mono
                        font.pixelSize: 13
                        font.bold: true
                    }

                    Text {
                        anchors.baseline: nameText.baseline
                        text: row.version
                        color: Theme.grey
                        font.family: Theme.mono
                        font.pixelSize: 11
                    }

                    Text {
                        anchors.baseline: nameText.baseline
                        visible: row.repo !== "local"
                        text: row.repo + (row.extra !== "" ? "  ·  " + row.extra : "") + (row.installed ? "  ·  installed" : "")
                        color: row.installed ? Theme.red : Theme.dim
                        font.family: Theme.ui
                        font.pixelSize: 11
                    }
                }

                Text {
                    visible: row.desc !== ""
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.desc
                    color: Theme.grey
                    font.family: Theme.ui
                    font.pixelSize: 12
                }
            }

            Btn {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 96
                height: 30
                active: row.isQueued
                label: row.installed ? (row.isQueued ? "Queued" : "Remove")
                                     : (row.isQueued ? "Added" : "Add")
                onClicked: page.toggle(row.name, row.installed, row.repo)
            }
        }

        Text {
            anchors.centerIn: parent
            width: parent.width - 60
            horizontalAlignment: Text.AlignCenter
            wrapMode: Text.WordWrap
            visible: results.count === 0 && page.mode === "search" && searchInput.text.trim().length === 0
            text: "Search for packages, add everything you want, then press Apply.\n" +
                  (page.source === "aur" ? "AUR packages are built from user recipes, so check before installing.\nYour password is asked in the terminal."
                                           : "Your password is asked once, in the terminal.")
            color: Theme.dim
            font.family: Theme.ui
            font.pixelSize: 12
            lineHeight: 1.4
        }
    }

    // the bar that appears once something is queued
    Rectangle {
        visible: page.queued > 0
        y: page.height - 58
        width: page.width
        height: 58
        radius: 12
        color: Theme.surface
        border.color: Theme.redDim
        border.width: 1

        Column {
            x: 16
            width: parent.width - 16 - 220
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            Text {
                text: page.summary()
                color: Theme.paper
                font.family: Theme.ui
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Text {
                width: parent.width
                elide: Text.ElideRight
                text: page.queueNames()
                color: Theme.grey
                font.family: Theme.mono
                font.pixelSize: 11
            }
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Btn {
                width: 80
                height: 34
                label: "Clear"
                onClicked: page.setQueue({})
            }

            Btn {
                width: 120
                height: 34
                active: true
                enabled: !page.busy
                opacity: enabled ? 1 : 0.4
                label: "Apply " + page.queued
                onClicked: page.apply()
            }
        }
    }
}
