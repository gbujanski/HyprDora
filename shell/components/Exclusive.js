.pragma library

// The one exclusive Expandable that is unfolded, across the shell: unfolding another folds it.
let unfolded = null;

/**
 * Notes that an exclusive Expandable unfolded or folded, folding the one unfolded before it.
 * @param {Item} item  the Expandable
 * @param {bool} expanded  whether it is now unfolded
 */
function changed(item, expanded) {
    if (expanded) {
        if (unfolded && unfolded !== item)
            unfolded.expanded = false;
        unfolded = item;
    } else if (unfolded === item) {
        unfolded = null;
    }
}
