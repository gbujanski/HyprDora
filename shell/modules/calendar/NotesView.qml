import QtQuick
import qs.config
import qs.components
import qs.services

// Quick notes, the calendar's notes tab: a search, the notes the last changed first, and a note opened in
// its place. An ordinary note shows its Markdown and is edited as plain text, saved a moment after each
// change. A secret note keeps its text hidden: showing it asks for the account's password, it hides again
// 30 seconds after the last change and when the calendar closes, and copying it keeps it out of the
// clipboard history.
Item {
    id: content

    // The height the tab may take; a long list or note scrolls within it.
    property real maxHeight: 400

    // The note open, 0 for a new one not saved yet, or -1 for the list. A new note is saved only once it
    // has some text, and an ordinary note left empty is deleted, so no empty note stays in the list.
    property int openId: -1
    readonly property var note: Notes.notes.find(n => n.id === openId) ?? null
    property bool editing: false
    // A secret note's text while shown; never kept once hidden.
    property bool revealed: false
    property string secretText: ""
    property bool asking: false
    property bool copied: false

    readonly property var shown: {
        const q = search.text.trim().toLowerCase();
        return Notes.notes.filter(n => q === "" || n.title.toLowerCase().includes(q) || (!n.secret && n.body.toLowerCase().includes(q)));
    }

    /**
     * Opens a note, or the list with -1.
     * @param {int} id  note
     * @param {bool} edit  whether it opens for editing
     */
    function open(id, edit) {
        leave();
        hide();
        openId = id;
        editing = edit;
        copied = false;
        noteFlick.contentY = 0;
        // Typing breaks a binding, so the fields are filled here.
        editor.text = note && !note.secret ? note.body : "";
        titleField.text = note?.title ?? "";
        if (edit)
            Qt.callLater(() => editor.forceActiveFocus());
    }

    /** Saves a change still waiting for its moment. */
    function flush() {
        if (saveTimer.running) {
            saveTimer.stop();
            saveTimer.triggered();
        }
    }

    /** Saves the open note, and deletes it if it is an ordinary note left empty. */
    function leave() {
        flush();
        if (note && !note.secret && note.body.trim() === "")
            Notes.remove(openId);
    }

    /**
     * Copies a shown secret's text, or a part of it, marked sensitive, and says so.
     * @param {string} text  what to copy
     */
    function copySelection(text) {
        Notes.copySecret(text);
        copied = true;
    }

    /** Hides a shown secret and forgets it. */
    function hide() {
        flush();
        revealed = false;
        secretText = "";
        secretEditor.text = "";
        secretFlick.contentY = 0;
        asking = false;
    }

    /** Shows the open secret note, asking for the password first unless it still counts. */
    function reveal() {
        if (!Notes.unlocked) {
            asking = true;
            Qt.callLater(() => password.focusInput());
            return;
        }
        asking = false;
        Notes.readSecret(openId, text => {
            secretText = text;
            secretEditor.text = text;
            revealed = true;
            hideTimer.restart();
        });
    }

    /**
     * Formats when a note last changed: the time today, the date otherwise.
     * @param {real} time  milliseconds since the epoch
     * @returns {string}
     */
    function when(time) {
        const date = new Date(time);
        const today = new Date().toDateString() === date.toDateString();
        return today ? I18n.time(date) : date.toLocaleString(I18n.locale, "d MMM yyyy");
    }

    implicitHeight: openId < 0 ? listView.implicitHeight : noteView.implicitHeight
    focus: true

    Keys.onEscapePressed: event => {
        if (content.openId >= 0)
            content.open(-1, false);
        else
            event.accepted = false;
    }

    Component.onCompleted: Qt.callLater(() => search.focusInput())
    // Closing the panel saves what was typed last.
    Component.onDestruction: leave()

    // A shown secret hides 30 seconds after it was shown or last changed.
    Timer {
        id: hideTimer
        interval: 30 * 1000
        onTriggered: content.hide()
    }

    // A change is saved a moment after typing stops.
    Timer {
        id: saveTimer
        interval: 600
        onTriggered: {
            // A new note is made with its first text.
            if (content.openId === 0) {
                if (editor.text.trim() === "")
                    return;
                content.openId = Notes.create();
            }
            if (!content.note)
                return;
            if (!content.note.secret) {
                if (editor.text !== content.note.body)
                    Notes.save(content.openId, editor.text);
                return;
            }
            if (titleField.text.trim() !== content.note.title)
                Notes.rename(content.openId, titleField.text);
            if (content.revealed)
                Notes.storeSecret(content.openId, content.secretText);
        }
    }

    Connections {
        target: Notes
        // Showing waits for the password, then reads the secret.
        function onUnlockedChanged() {
            if (Notes.unlocked && content.asking)
                content.reveal();
        }
    }

    Column {
        id: listView

        width: parent.width
        visible: content.openId < 0
        spacing: 8

        Row {
            width: parent.width
            spacing: 6

            TextField {
                id: search
                width: parent.width - newButton.width - parent.spacing
                placeholder: I18n.t("notes.search")
                onAccepted: {
                    if (content.shown.length > 0)
                        content.open(content.shown[0].id, false);
                }
            }

            IconButton {
                id: newButton
                anchors.verticalCenter: parent.verticalCenter
                icon: Icons.plus
                tooltip: I18n.t("notes.new")
                onClicked: {
                    search.clear();
                    content.open(0, true);
                }
            }
        }

        EmptyState {
            visible: content.shown.length === 0
            width: parent.width
            text: Notes.notes.length === 0 ? I18n.t("notes.empty") : I18n.t("notes.noMatch")
        }

        ScrollArea {
            id: list
            width: parent.width
            height: Math.min(listColumn.implicitHeight, Math.max(120, content.maxHeight - 60))
            visible: content.shown.length > 0
            contentHeight: listColumn.implicitHeight

            Column {
                id: listColumn
                width: list.usableWidth
                spacing: 2

                Repeater {
                    model: content.shown

                    ItemRow {
                        required property var modelData
                        width: listColumn.width
                        icon: modelData.secret ? Icons.lock : Icons.note
                        iconColor: modelData.secret ? Theme.accent : Theme.foreground
                        title: modelData.title || I18n.t("notes.untitled")
                        subtitle: content.when(modelData.modified)
                        onClicked: content.open(modelData.id, false)
                    }
                }
            }
        }
    }

    Column {
        id: noteView

        width: parent.width
        visible: content.openId === 0 || content.note !== null
        spacing: 8

        Row {
            width: parent.width
            spacing: 2

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: Icons.back
                tooltip: I18n.t("notes.back")
                onClicked: content.open(-1, false)
            }

            // A secret note's own title; an ordinary note's is its first line.
            TextField {
                id: titleField
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 4 * 34 - parent.spacing * 4
                visible: content.note?.secret ?? false
                placeholder: I18n.t("notes.titlePlaceholder")
                onTextChanged: {
                    if (content.note?.secret && text.trim() !== content.note.title)
                        saveTimer.restart();
                }
            }

            Item {
                visible: !titleField.visible
                width: parent.width - 4 * 34 - parent.spacing * 4
                height: 1
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !(content.note?.secret ?? false)
                icon: Icons.pencil
                iconColor: content.editing ? Theme.accent : Theme.muted
                tooltip: content.editing ? I18n.t("notes.preview") : I18n.t("notes.edit")
                onClicked: {
                    // The preview lays the text out otherwise, so neither keeps the other's place.
                    content.editing = !content.editing;
                    noteFlick.contentY = 0;
                    if (content.editing) {
                        editor.forceActiveFocus();
                        noteFlick.ensureVisible(editor.cursorRectangle);
                    }
                }
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: content.note?.secret ?? false
                active: content.revealed
                icon: Icons.copy
                iconColor: content.copied ? Theme.accent : Theme.muted
                tooltip: I18n.t("notes.copy")
                onClicked: {
                    content.copySelection(content.secretText);
                }
            }

            // An ordinary note becomes secret at once; a secret one becomes ordinary once shown.
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                active: content.note !== null && (!content.note.secret || content.revealed)
                icon: content.note?.secret ? Icons.lockOpen : Icons.lock
                iconColor: Theme.muted
                tooltip: content.note?.secret ? I18n.t("notes.makeOrdinary") : I18n.t("notes.makeSecret")
                onClicked: {
                    if (content.note.secret) {
                        Notes.setSecret(content.openId, false, content.secretText);
                        editor.text = content.secretText;
                        content.hide();
                    } else {
                        Notes.setSecret(content.openId, true, editor.text);
                    }
                }
            }

            DeleteButton {
                anchors.verticalCenter: parent.verticalCenter
                label: I18n.t("notes.delete")
                onConfirmed: {
                    const id = content.openId;
                    content.open(-1, false);
                    if (id > 0)
                        Notes.remove(id);
                }
            }
        }

        // An ordinary note: its Markdown to read, or its text to edit.
        Rectangle {
            width: parent.width
            height: Math.max(160, Math.min(Math.max(editor.implicitHeight, preview.implicitHeight) + 20, content.maxHeight - 60))
            visible: !(content.note?.secret ?? false)
            radius: Theme.radius
            color: Theme.surface
            border.width: 1
            border.color: editor.activeFocus ? Theme.accent : Theme.surfaceHover

            ScrollArea {
                id: noteFlick
                roomForBar: true
                anchors {
                    fill: parent
                    margins: 10
                }
                contentHeight: content.editing ? editor.implicitHeight : preview.implicitHeight

                TextEdit {
                    id: editor
                    width: noteFlick.usableWidth
                    visible: content.editing
                    wrapMode: TextEdit.Wrap
                    color: Theme.foreground
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    onTextChanged: {
                        if (activeFocus)
                            saveTimer.restart();
                    }
                    onCursorRectangleChanged: {
                        if (activeFocus)
                            noteFlick.ensureVisible(cursorRectangle);
                    }
                }

                // Read-only rather than a label, so a part can be selected and copied with Ctrl+C. Its links stay
                // Qt's blue: a text edit has no link color, and Markdown links take the application's palette.
                TextEdit {
                    id: preview
                    width: noteFlick.usableWidth
                    visible: !content.editing
                    readOnly: true
                    selectByMouse: true
                    text: editor.text !== "" ? editor.text : I18n.t("notes.emptyNote")
                    color: editor.text !== "" ? Theme.foreground : Theme.muted
                    textFormat: editor.text !== "" ? TextEdit.MarkdownText : TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    onLinkActivated: link => Qt.openUrlExternally(link)

                    HoverHandler {
                        cursorShape: preview.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                    }
                }
            }
        }

        // A secret note: hidden until shown, then its text to edit.
        Column {
            width: parent.width
            visible: content.note?.secret ?? false
            spacing: 8

            Rectangle {
                width: parent.width
                height: 80
                visible: !content.revealed
                radius: Theme.radius
                color: Theme.surface

                Row {
                    anchors.centerIn: parent
                    spacing: 10

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "••••••••"
                        color: Theme.muted
                    }

                    TextButton {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !content.asking
                        text: I18n.t("notes.show")
                        onClicked: content.reveal()
                    }
                }
            }

            // The account's password, as on the lock screen; it counts for five minutes.
            Column {
                width: parent.width
                visible: content.asking && !content.revealed
                spacing: 6

                TextField {
                    id: password
                    width: parent.width
                    secret: true
                    placeholder: I18n.t("notes.password")
                    onAccepted: {
                        Notes.unlock(text);
                        clear();
                    }
                    onCancelled: content.asking = false
                }

                Label {
                    visible: Notes.checkError !== "" && !Notes.checking
                    text: I18n.t("notes.wrongPassword")
                    color: Theme.error
                    font.pixelSize: Theme.fontSizeSmall
                }
            }

            Rectangle {
                width: parent.width
                height: Math.max(120, Math.min(secretEditor.implicitHeight + 20, content.maxHeight - 80))
                visible: content.revealed
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: secretEditor.activeFocus ? Theme.accent : Theme.surfaceHover

                ScrollArea {
                    id: secretFlick
                    roomForBar: true
                    anchors {
                        fill: parent
                        margins: 10
                    }
                    contentHeight: secretEditor.implicitHeight

                    TextEdit {
                        id: secretEditor
                        width: secretFlick.usableWidth
                        wrapMode: TextEdit.Wrap
                        color: Theme.foreground
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.accentText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                        // Input method hints are off so a secret never reaches their history.
                        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                        // Copying and cutting go through the copy button's way, marked sensitive, rather than
                        // Qt's clipboard, which the clipboard history would keep.
                        Keys.onPressed: event => {
                            const copy = event.matches(StandardKey.Copy);
                            const cut = event.matches(StandardKey.Cut);
                            if (!copy && !cut)
                                return;
                            event.accepted = true;
                            if (selectedText === "")
                                return;
                            content.copySelection(selectedText);
                            if (cut)
                                remove(selectionStart, selectionEnd);
                        }
                        onCursorRectangleChanged: {
                            if (activeFocus)
                                secretFlick.ensureVisible(cursorRectangle);
                        }
                        onTextChanged: {
                            if (!activeFocus || text === content.secretText)
                                return;
                            content.secretText = text;
                            hideTimer.restart();
                            saveTimer.restart();
                        }
                    }
                }
            }

            Label {
                width: parent.width
                visible: content.copied
                text: I18n.t("notes.copied")
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
            }
        }
    }
}
