package dev.dnbg.inbox

/** What the inbox needs of the part of the app that gets the machines' pushes. */
interface Pushes {
    /** The id this phone registers under. */
    val phone: String

    /** The phone as it registers with a machine, or null when it can get no pushes. Throws IOException when its token can't be had now. */
    suspend fun registration(): RegisterRequest?

    /** [list] was read from [host], and, with [seen], the open app shows it. */
    fun listed(host: String, list: ItemList, seen: Boolean)

    /** The operator removed [host]. */
    fun removed(host: String)
}
