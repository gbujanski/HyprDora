import QtQuick
import QtTest
import "../../shell/components/Exclusive.js" as Exclusive

TestCase {
    id: test

    name: "Exclusive"

    component Section: QtObject {
        property bool expanded: false
        onExpandedChanged: Exclusive.changed(this, expanded)
    }

    Section {
        id: first
    }

    Section {
        id: second
    }

    function cleanup() {
        first.expanded = false;
        second.expanded = false;
    }

    function test_unfoldingFoldsTheOther() {
        first.expanded = true;
        second.expanded = true;
        verify(!first.expanded);
        verify(second.expanded);
        compare(Exclusive.unfolded, second);
    }

    function test_foldingLeavesNoneUnfolded() {
        first.expanded = true;
        first.expanded = false;
        compare(Exclusive.unfolded, null);
    }
}
