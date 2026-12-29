import QtQuick
import QtTest

// QuickNotesCard driven by real key presses, over the real sync engine with
// no network (FakeService.qml). Run by `node tests/quicknotes.test.js`, which
// copies this next to the plugin's files and gives qmltestrunner the stand-in
// qs.Common and qs.Widgets modules under stubs/.
//
// The rows, bottom (index 0) to top: gamma, beta, alpha; "ancient" is done
// a month ago and hidden.
Item {
    id: root

    property int closes: 0

    width: 800
    height: 700

    FakeService {
        id: svc
    }

    QuickNotesCard {
        id: card

        anchors.fill: parent
        service: svc
        onCloseRequested: root.closes++
    }

    TestCase {
        id: tc

        property var field: null

        function ctrl(key) {
            keyClick(key, Qt.ControlModifier);
        }

        function task(summary) {
            return svc.tasks.find(t => t.summary === summary) || null;
        }

        function uidOf(summary) {
            const t = task(summary);
            return t ? t.uid : "<" + summary + " not there>";
        }

        function shown(summary) {
            return card.rows.some(r => r.summary === summary);
        }

        function init() {
            field = findChild(card, "field");
            field.text = "";
            card.hideCompleted = false;
            root.closes = 0;
            svc.seed();
            card.opened();
            tryVerify(() => tc.field.activeFocus, 3000, "the field has the keyboard");
        }

        function test_typing_goes_to_the_field_and_enter_adds() {
            keyClick(Qt.Key_H);
            keyClick(Qt.Key_I);
            compare(field.text, "hi");
            keyClick(Qt.Key_Return);
            compare(field.text, "");
            verify(task("hi"), "added");
            compare(card.rows[0].summary, "hi", "newest right above the field");
            compare(card.selectedUid, "");
            verify(task("hi").pending, "waiting to be sent");
        }

        function test_shift_enter_is_a_new_line_and_the_rest_are_notes() {
            field.text = "title";
            field.cursorPosition = 5;
            keyClick(Qt.Key_Return, Qt.ShiftModifier);
            compare(field.text, "title\n");
            keyClick(Qt.Key_N);
            keyClick(Qt.Key_O);
            compare(field.text, "title\nno");
            keyClick(Qt.Key_Return);
            const t = task("title");
            verify(t, "added");
            compare(t.description, "no");
        }

        function test_enter_on_blank_adds_nothing() {
            const n = svc.tasks.length;
            field.text = "  \n ";
            keyClick(Qt.Key_Return);
            compare(svc.tasks.length, n);
        }

        function test_ctrl_k_and_j_walk_the_list() {
            ctrl(Qt.Key_K);
            compare(card.selectedUid, uidOf("gamma"));
            ctrl(Qt.Key_K);
            compare(card.selectedUid, uidOf("beta"));
            ctrl(Qt.Key_K);
            compare(card.selectedUid, uidOf("alpha"));
            ctrl(Qt.Key_K);
            compare(card.selectedUid, uidOf("alpha"), "stops at the top");
            ctrl(Qt.Key_J);
            compare(card.selectedUid, uidOf("beta"));
            ctrl(Qt.Key_J);
            compare(card.selectedUid, uidOf("gamma"));
            ctrl(Qt.Key_J);
            compare(card.selectedUid, "", "back at the field");
            ctrl(Qt.Key_J);
            compare(card.selectedUid, "");
        }

        function test_ctrl_k_leaves_the_draft_alone() {
            field.text = "a";
            field.cursorPosition = 0;
            ctrl(Qt.Key_K);
            compare(field.text, "a", "not the field's delete-to-end-of-line");
            compare(card.selectedUid, uidOf("beta"));
            ctrl(Qt.Key_J);
            compare(card.selectedUid, uidOf("gamma"));
            compare(field.text, "a");
        }

        function test_ctrl_enter_marks_done_and_back() {
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_K);
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            verify(task("beta").completed, "done");
            compare(card.selectedUid, uidOf("beta"), "still selected");
            compare(card.rows[1].uid, uidOf("beta"), "still in its place");
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            verify(!task("beta").completed, "open again");
            compare(svc.status.waiting, 0, "back to what the server has: nothing to send");
        }

        function test_ctrl_enter_with_nothing_selected_does_nothing() {
            field.text = "x";
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            compare(field.text, "x");
            verify(!task("x"));
            verify(svc.tasks.every(t => !t.completed || t.summary === "ancient"));
        }

        function test_ctrl_h_hides_completed_even_during_search() {
            field.text = "a";
            field.cursorPosition = 0;
            compare(card.rows.length, 4);
            ctrl(Qt.Key_H);
            verify(card.hideCompleted);
            verify(!shown("ancient"));
            compare(card.selectedUid, uidOf("gamma"));
            ctrl(Qt.Key_Return);
            verify(task("gamma").completed);
            verify(!shown("gamma"));
            compare(card.selectedUid, uidOf("beta"));
            ctrl(Qt.Key_H);
            compare(card.rows.length, 4);
            compare(card.selectedUid, uidOf("beta"));
            compare(field.text, "a");
            compare(field.cursorPosition, 0);
            ctrl(Qt.Key_U);
            verify(!shown("ancient"), "normal age rules apply again");
            verify(shown("gamma"));
            ctrl(Qt.Key_H);
            verify(!shown("gamma"));
        }

        function test_ctrl_n_p_cycle_lists_and_keep_draft() {
            keyClick(Qt.Key_H, Qt.AltModifier);
            field.text = "beta";
            field.cursorPosition = 2;
            ctrl(Qt.Key_H);
            ctrl(Qt.Key_N);
            compare(svc.listTitle, "school");
            compare(card.activeTag, "");
            compare(card.selectedUid, "");
            verify(card.hideCompleted);
            compare(field.text, "beta");
            compare(field.cursorPosition, 2);
            ctrl(Qt.Key_N);
            compare(svc.listTitle, "work");
            ctrl(Qt.Key_N);
            compare(svc.listTitle, "main", "wraps forward");
            compare(card.selectedUid, uidOf("beta"));
            ctrl(Qt.Key_P);
            compare(svc.listTitle, "work", "wraps backward");
            keyClick(Qt.Key_Return);
            const created = uidOf("beta");
            verify(task("beta"));
            ctrl(Qt.Key_P);
            compare(svc.listTitle, "school");
            verify(!task("beta"));
            ctrl(Qt.Key_P);
            compare(svc.listTitle, "main");
            verify(uidOf("beta") !== created);
            ctrl(Qt.Key_P);
            compare(uidOf("beta"), created);
        }

        function test_first_list_shortcut_waits_for_discovery_and_can_be_cancelled() {
            svc.seed(true);
            field.text = "draft";
            ctrl(Qt.Key_P);
            compare(svc.listTitle, "main");
            keyClick(Qt.Key_Return);
            verify(!task("draft"), "do not save in the previous list");
            svc.seed();
            tryCompare(svc, "listTitle", "work");
            compare(field.text, "draft");
            svc.seed(true);
            ctrl(Qt.Key_N);
            keyClick(Qt.Key_Escape);
            compare(card.pendingListStep, 0);
            svc.seed();
            compare(svc.listTitle, "main");
            compare(root.closes, 0);
        }

        function test_list_shortcuts_leave_an_edit_in_place() {
            ctrl(Qt.Key_E);
            ctrl(Qt.Key_N);
            ctrl(Qt.Key_P);
            ctrl(Qt.Key_H);
            verify(card.editing);
            compare(svc.listTitle, "main");
            compare(field.text, "gamma\ng notes");
            verify(!card.hideCompleted);
            keyClick(Qt.Key_Escape);
        }

        function test_ctrl_delete_deletes_and_ctrl_z_brings_it_back() {
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_K);
            const beta = uidOf("beta");
            keyClick(Qt.Key_Delete, Qt.ControlModifier);
            verify(!task("beta"), "gone at once");
            compare(card.selectedUid, uidOf("alpha"), "on the row that took its place");
            verify(card.undoActive);
            ctrl(Qt.Key_Z);
            verify(task("beta"), "back");
            compare(card.selectedUid, beta);
            verify(!card.undoActive);
            compare(svc.status.waiting, 0, "the delete never left");
        }

        function test_ctrl_delete_with_nothing_selected_is_the_fields() {
            const n = svc.tasks.length;
            field.text = "one two";
            field.cursorPosition = 0;
            keyClick(Qt.Key_Delete, Qt.ControlModifier);
            compare(svc.tasks.length, n, "no task deleted");
            verify(field.text !== "one two", "a word went instead");
        }

        function test_ctrl_z_is_the_fields_own_otherwise() {
            keyClick(Qt.Key_A);
            compare(field.text, "a");
            ctrl(Qt.Key_Z);
            compare(field.text, "", "typing undone");
        }

        function test_typing_searches_and_enter_still_saves() {
            keyClick(Qt.Key_B);
            verify(card.searching);
            keyClick(Qt.Key_E);
            compare(card.rows.length, 1);
            compare(card.selectedUid, uidOf("beta"), "the match is picked");
            keyClick(Qt.Key_Return);
            compare(field.text, "");
            verify(!card.searching);
            compare(card.selectedUid, "");
            compare(card.rows.length, 4);
            verify(task("be"), "Enter saves the draft with a match selected");
            verify(task("beta"), "the match is unchanged");
        }

        function test_slash_is_literal_in_a_new_task() {
            keyClick(Qt.Key_Slash);
            keyClick(Qt.Key_B);
            compare(card.query, "/b");
            compare(card.rows.length, 0, "a slash is part of the text");
            keyClick(Qt.Key_Return);
            verify(task("/b"));
            field.text = "/b";
            compare(card.selectedUid, uidOf("/b"));
        }

        function test_search_finds_old_done_tasks_until_cleared() {
            verify(!shown("ancient"), "hidden: done a month ago");
            field.text = "anc";
            compare(card.selectedUid, uidOf("ancient"));
            ctrl(Qt.Key_U);
            verify(!shown("ancient"));
            compare(card.selectedUid, "");
            field.text = "anc";
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            verify(!task("ancient").completed, "and opened again right there");
        }

        function test_ctrl_enter_during_a_search_marks_the_match() {
            field.text = "gam";
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            verify(task("gamma").completed);
            verify(card.searching, "still searching");
        }

        function test_search_ignores_case_and_accents() {
            svc.add("Çarşı İzni");
            field.text = "carsi izni";
            compare(card.rows.length, 1);
            compare(card.rows[0].summary, "Çarşı İzni");
            field.text = "NOTES";
            compare(card.rows.length, 1, "the notes are searched too");
            compare(card.rows[0].summary, "gamma");
            compare(card.selectedUid, uidOf("gamma"), "selected even when the count stays the same");
        }

        function test_alt_h_and_l_cycle_tags_and_all_in_both_directions() {
            compare(card.activeTag, "");
            keyClick(Qt.Key_H, Qt.AltModifier);
            compare(card.activeTag, "Work");
            compare(card.rows.length, 2);
            verify(shown("alpha") && shown("beta"));
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.activeTag, "");
            compare(card.rows.length, 3);
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.activeTag, "Errands");
            compare(card.rows.length, 1);
            verify(shown("alpha"));
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.activeTag, "Home");
            compare(card.rows.length, 1);
            verify(shown("gamma"));
            keyClick(Qt.Key_H, Qt.AltModifier);
            compare(card.activeTag, "Errands");
            compare(field.text, "");
        }

        function test_cycling_tags_filters_the_draft_and_preserves_the_cursor() {
            field.text = "a";
            field.cursorPosition = 0;
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.selectedUid, uidOf("alpha"));
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.selectedUid, uidOf("gamma"));
            compare(field.cursorPosition, 0);
            compare(field.text, "a");
            field.text = "be";
            compare(card.rows.length, 0);
            compare(card.selectedUid, "");
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.rows.length, 1);
            compare(card.selectedUid, uidOf("beta"));
            keyClick(Qt.Key_Return);
            compare(card.activeTag, "");
            compare(card.rows[0].summary, "be");
            compare(card.rows[0].tags.length, 0, "a filter doesn't change what is saved");
        }

        function test_tag_chips_on_tasks_and_clicking_the_filter() {
            const bar = findChild(card, "tagBar");
            const list = findChild(card, "taskList");
            tryVerify(() => !!bar.itemAtIndex(3) && !!list.itemAtIndex(2));
            const chips = findChild(list.itemAtIndex(2), "taskTags");
            compare(chips.count, 2);
            compare(chips.itemAt(0).label, "Errands");
            compare(chips.itemAt(1).label, "Work");
            compare(bar.currentItem.label, "All");
            mouseClick(bar.itemAtIndex(3));
            compare(card.activeTag, "Work");
            verify(bar.itemAtIndex(3).active);
            verify(field.activeFocus);
            keyClick(Qt.Key_B);
            compare(card.selectedUid, uidOf("beta"));
            mouseClick(bar.itemAtIndex(0));
            compare(card.activeTag, "");
            compare(field.text, "b");
        }

        function test_removing_the_last_task_with_a_tag_resets_the_filter() {
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.activeTag, "Errands");
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_Delete);
            compare(card.activeTag, "");
            compare(card.rows.length, 2);
            ctrl(Qt.Key_Z);
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.activeTag, "Errands");
            verify(shown("alpha"));
        }

        function test_no_tags_hides_the_bar_and_cycling_does_nothing() {
            svc.tasks = svc.tasks.map(t => Object.assign({}, t, { tags: [] }));
            verify(!findChild(card, "tagBar").visible);
            field.text = "ga";
            keyClick(Qt.Key_H, Qt.AltModifier);
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(card.activeTag, "");
            compare(card.selectedUid, uidOf("gamma"));
            compare(field.text, "ga");
        }

        function test_tag_and_draft_survive_editing_a_match() {
            keyClick(Qt.Key_H, Qt.AltModifier);
            field.text = "be";
            ctrl(Qt.Key_E);
            verify(card.editing);
            ctrl(Qt.Key_U);
            keyClick(Qt.Key_X);
            keyClick(Qt.Key_L, Qt.AltModifier);
            compare(field.text, "x");
            compare(card.rows.length, 2, "only the tag applies while editing");
            keyClick(Qt.Key_Escape);
            compare(field.text, "be");
            compare(card.activeTag, "Work");
            compare(card.rows.length, 1);
            compare(card.selectedUid, uidOf("beta"));
        }

        function test_renaming_a_match_selects_the_remaining_match() {
            keyClick(Qt.Key_H, Qt.AltModifier);
            field.text = "a";
            compare(card.selectedUid, uidOf("beta"));
            ctrl(Qt.Key_E);
            ctrl(Qt.Key_U);
            keyClick(Qt.Key_X);
            keyClick(Qt.Key_Return);
            compare(field.text, "a");
            compare(card.activeTag, "Work");
            compare(card.rows.length, 1);
            compare(card.selectedUid, uidOf("alpha"));
            compare(task("x").tags[0], "Work");
        }

        function test_escape_steps_back_then_closes() {
            field.text = "gam";
            keyClick(Qt.Key_L, Qt.AltModifier);
            keyClick(Qt.Key_Escape);
            compare(card.activeTag, "");
            compare(card.selectedUid, uidOf("gamma"));
            compare(root.closes, 0);
            keyClick(Qt.Key_Escape);
            compare(card.selectedUid, "");
            compare(root.closes, 0);
            keyClick(Qt.Key_Escape);
            compare(root.closes, 1);
            compare(field.text, "gam", "Esc leaves the draft intact");
        }

        function test_arrows_walk_only_when_the_field_is_empty() {
            keyClick(Qt.Key_Up);
            compare(card.selectedUid, uidOf("gamma"));
            keyClick(Qt.Key_Down);
            compare(card.selectedUid, "");
            field.text = "a\na";
            field.cursorPosition = 3;
            keyClick(Qt.Key_Up);
            compare(card.selectedUid, uidOf("gamma"), "with text there, Up leaves the match selected");
        }

        function test_ctrl_r_syncs() {
            ctrl(Qt.Key_R);
            compare(svc.syncs, 1);
        }

        function test_reopening_keeps_a_draft_but_resets_the_tag() {
            field.text = "gam";
            keyClick(Qt.Key_H, Qt.AltModifier);
            card.opened();
            compare(field.text, "gam");
            compare(card.activeTag, "");
            compare(card.selectedUid, uidOf("gamma"));
            field.text = "/path";
            card.opened();
            compare(field.text, "/path");
        }

        function test_ctrl_e_edits_the_selected_task_and_enter_saves() {
            field.text = "a";
            ctrl(Qt.Key_K);
            const beta = uidOf("beta");
            ctrl(Qt.Key_E);
            verify(card.editing);
            compare(field.text, "beta", "its text, to change");
            compare(field.cursorPosition, 4, "the cursor at the end");
            keyClick(Qt.Key_Exclam, Qt.ShiftModifier);
            keyClick(Qt.Key_Return, Qt.ShiftModifier);
            keyClick(Qt.Key_N);
            keyClick(Qt.Key_Return);
            verify(!card.editing);
            compare(task("beta!") ? task("beta!").uid : "", beta, "renamed, the same task");
            compare(task("beta!").description, "n", "the lines after the first are its notes");
            verify(task("beta!").pending, "waiting to be sent");
            compare(field.text, "a", "what was typed is back");
            compare(card.selectedUid, beta, "still selected");
            compare(svc.tasks.length, 4, "nothing added");
        }

        function test_ctrl_e_with_nothing_selected_is_the_newest_and_esc_leaves_it() {
            ctrl(Qt.Key_E);
            verify(card.editing);
            compare(field.text, "gamma\ng notes", "title and notes");
            compare(card.selectedUid, uidOf("gamma"));
            keyClick(Qt.Key_X);
            keyClick(Qt.Key_Escape);
            verify(!card.editing);
            compare(field.text, "");
            verify(task("gamma"), "left as it was");
            compare(svc.status.waiting, 0);
            compare(root.closes, 0, "Esc left the edit, not the window");
        }

        function test_an_edit_left_blank_or_unchanged_changes_nothing() {
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_E);
            keyClick(Qt.Key_Return);
            compare(svc.status.waiting, 0, "unchanged");
            ctrl(Qt.Key_E);
            ctrl(Qt.Key_U);
            compare(field.text, "", "Ctrl+U clears the field");
            keyClick(Qt.Key_Return);
            verify(!card.editing);
            verify(task("gamma"), "a blank title is no title: left as it was");
            compare(svc.status.waiting, 0);
        }

        function test_slash_is_not_a_search_while_editing() {
            ctrl(Qt.Key_E);
            ctrl(Qt.Key_U);
            keyClick(Qt.Key_Slash);
            keyClick(Qt.Key_A);
            verify(!card.searching);
            compare(card.rows.length, 3, "the list stays whole");
            keyClick(Qt.Key_Return);
            verify(task("/a"), "a title like any other");
        }

        function test_reopening_leaves_an_edit() {
            field.text = "gam";
            ctrl(Qt.Key_E);
            verify(card.editing);
            keyClick(Qt.Key_X);
            card.opened();
            verify(!card.editing);
            compare(field.text, "gam");
            verify(task("gamma"));
        }

        function test_deleting_the_task_being_edited_ends_the_edit() {
            field.text = "a";
            ctrl(Qt.Key_E);
            keyClick(Qt.Key_Delete, Qt.ControlModifier);
            verify(!card.editing);
            verify(!task("gamma"), "deleted");
            compare(field.text, "a");
            compare(card.selectedUid, uidOf("beta"), "on the row that took its place");
        }

        function test_ctrl_shift_c_copies_the_selected_task() {
            const copy = () => keyClick(Qt.Key_C, Qt.ControlModifier | Qt.ShiftModifier);
            copy();
            compare(svc.copied, "gamma\ng notes", "nothing selected: the newest, its title and notes");
            verify(card.noteText.indexOf("Copied “gamma”") === 0, "and says so");
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_K);
            copy();
            compare(svc.copied, "beta");
            compare(svc.copies, 2);
            compare(field.text, "", "the field is not touched");
            field.text = "nothing like this";
            copy();
            compare(svc.copies, 2);
            compare(card.noteText, "No task to copy");
        }

        function test_ctrl_o_opens_the_first_link_and_closes() {
            svc.add("read https://example.com/a?b=1&c=2.\nand www.example.org");
            ctrl(Qt.Key_O);
            compare(svc.opened.join(), "https://example.com/a?b=1&c=2");
            compare(root.closes, 1, "out of the browser's way");
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_K);
            ctrl(Qt.Key_O);
            compare(svc.opened.length, 1);
            compare(card.noteText, "No link in “gamma”");
            compare(root.closes, 1, "nothing opened, still here");
        }

        function test_clicking_a_link_opens_that_one_and_beside_it_selects() {
            svc.add("https://example.com/first now\nhttps://example.com/x?a=1&b=2 <b>");
            const list = findChild(card, "taskList");
            tryVerify(() => list.itemAtIndex(0) && list.itemAtIndex(0).task.summary.indexOf("https") === 0);
            const row = list.itemAtIndex(0);
            const notes = findChild(row, "taskNotes");
            tryVerify(() => notes.width > 0 && notes.linkAt(10, notes.height / 2) !== "");
            mouseClick(notes, 10, notes.height / 2);
            compare(svc.opened.join(), "https://example.com/x?a=1&b=2", "the one clicked, not the first");
            compare(card.selectedUid, "", "opening is not selecting");
            const title = findChild(row, "taskTitle");
            mouseClick(title, title.width - 5, title.height / 2);
            compare(svc.opened.length, 1, "beside the link");
            compare(card.selectedUid, row.task.uid);
        }

        function test_the_link_button_shows_only_with_a_link() {
            svc.add("https://example.com");
            const list = findChild(card, "taskList");
            tryVerify(() => list.itemAtIndex(1) && list.itemAtIndex(1).task.summary === "gamma");
            verify(findChild(list.itemAtIndex(0), "openLink").visible);
            verify(!findChild(list.itemAtIndex(1), "openLink").visible);
            findChild(list.itemAtIndex(0), "openLink").clicked();
            compare(svc.opened.join(), "https://example.com");
        }

        function test_mail_button_and_ctrl_o_use_the_task_url() {
            const link = "https://matrix.to/#/!mail:test/$reply";
            svc.tasks = [Object.assign({}, task("gamma"), {url: link, description: "https://example.com"})];
            const list = findChild(card, "taskList");
            tryVerify(() => list.itemAtIndex(0)?.firstLink === link);
            const button = findChild(list.itemAtIndex(0), "openLink");
            verify(button.visible);
            button.clicked();
            ctrl(Qt.Key_O);
            compare(svc.opened.join(), link + "," + link);
            const notes = findChild(list.itemAtIndex(0), "taskNotes");
            tryVerify(() => notes.linkAt(10, notes.height / 2) !== "");
            mouseClick(notes, 10, notes.height / 2);
            compare(svc.opened[2], "https://example.com");
        }

        function test_opening_a_link_keeps_an_edit() {
            svc.add("https://example.com");
            ctrl(Qt.Key_E);
            keyClick(Qt.Key_X);
            ctrl(Qt.Key_O);
            compare(svc.opened.length, 1);
            verify(card.editing);
            compare(field.text, "https://example.comx");
            compare(root.closes, 0);
        }

        function test_ctrl_w_and_ctrl_u_in_the_field() {
            field.text = "one two three";
            field.cursorPosition = field.text.length;
            ctrl(Qt.Key_W);
            compare(field.text, "one two ");
            ctrl(Qt.Key_W);
            compare(field.text, "one ");
            field.text = "a\nb c";
            field.cursorPosition = 2;
            ctrl(Qt.Key_U);
            compare(field.text, "", "everything, not only up to the cursor");
        }

        function test_done_in_this_sitting_stays_until_it_ends() {
            svc.keepDoneHours = 0;
            ctrl(Qt.Key_K);
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            verify(task("gamma").completed);
            verify(shown("gamma"), "stays while the window is open");
            card.opened();
            verify(!shown("gamma"), "gone once it opens again");
        }

        name: "QuickNotesCard"
        when: windowShown
    }
}
