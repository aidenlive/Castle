package com.aidenlive.castle.core.crp

/**
 * Follows a receiver's status across long-polls (crp-v1.md #5). Keeps the newest status by
 * `seq`, and resets when `bootId` changes: `seq` restarts from 0 after a receiver restart, so
 * the old cursor would otherwise hide every new status. A missing `bootId` is tolerated.
 */
class StatusCursor {
    var current: Status? = null
        private set

    /** The `since` value for the next long-poll; null means "answer now". */
    val since: Long? get() = current?.seq

    /** Returns true when [s] became the current status. */
    @Synchronized
    fun accept(s: Status): Boolean {
        val cur = current
        val restarted = cur != null && s.bootId != null && cur.bootId != null && s.bootId != cur.bootId
        if (cur == null || restarted || s.seq >= cur.seq) {
            current = s
            return true
        }
        return false
    }

    @Synchronized
    fun reset() {
        current = null
    }
}
