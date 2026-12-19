---
name: roadmap
description: Write new topics from the author into docs/roadmap.md - check each against what is already done or decided, group them, order everything anew. Use when the author gives one or more topics, ideas or faults to do later, also during other work, or asks to reorder the roadmap.
---

# New topics from the author

They go into `docs/roadmap.md` first; nothing is built or fixed yet, and the `fix` and `feature` skills start only when an item's turn comes. The exception is a topic the author asks to have done now. Topics sent during other work are written down the same way, without interrupting that work.

1. **Check each topic** against the whole roadmap, what `tools/doc.py -s WORD...` finds on it (the documentation, the changelog, the roadmap's history and the commit messages) and, where there is one, the agent's memory. One already in the roadmap is not added again; what the author's words add to it amends the item.
2. **Ask before adding** a topic that is already done, was knowingly postponed or rejected, or breaks a rule of the project: say which, where it is written and why, and ask what to do with it. Ask too when it is unclear what a topic means, rather than guess. The other topics do not wait for the answer.
3. **Group** related topics, the items already in the roadmap included, into one item where they touch the same code or are tested together; not where one would only hold up the other. No topic is lost in a group: each stays named in it. Small faults of one area, such as the hotspot's, are one group.
4. **Order everything anew**, old items and new: what the author puts first goes to the top, in the order given, marked *the author's order*; an item so marked from an earlier list keeps its place unless the author says otherwise, and where two such orders collide, ask. The rest is the agent's to order: security and loss of data, then faults in what is used daily, then what other items depend on, then features by use against effort. What is not worth doing soon goes under Later, what another program holds up under Waiting for others.
5. **Write an item so that a later session understands it** without this conversation: what is wrong or wanted, where, and what the author said of it. One that needs the author's choice is marked *the author's decision*.
6. **Report** the new order briefly: what was added, grouped, moved and why, and what waits for an answer. The roadmap's change is a commit of its own, when the author asks.
