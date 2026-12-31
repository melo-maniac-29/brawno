package app.brawno

import org.json.JSONArray
import org.json.JSONObject

/** The extra of a tapped message: which of the app's own pages to open. */
const val OPEN_PAGE = "app.brawno.open"
val PAGES = Regex("open/(people|trainer|meet/[0-9a-f]{32})")

/** What an alert says, and which page a tap opens. */
data class Said(val title: String, val body: String, val open: String)

private const val HOUR = 3_600_000L

/**
 * The words for a message of [kind] to the account [me]. A message holds nothing else, so they are made
 * from the planned workouts as the service gives them now ([meets]) and as this phone last had them
 * ([known]). Where they do not say which one is meant, the sentence is a general one. Null for a kind
 * this app does not know.
 */
fun pushWords(
    kind: String,
    me: String,
    meets: JSONArray?,
    known: JSONArray?,
    more: Boolean,
    now: Long,
    moment: (Long) -> String,
): Said? {
    val general = when (kind) {
        "asked" -> "Someone asks you to train"
        "answered" -> "Someone answered your invitation"
        "changed" -> "A planned workout changed"
        "cancelled" -> "A planned workout was cancelled"
        "started" -> "Your planned workout has started"
        "trainer" -> return Said("Your trainer changed your plan", "Open Brawno to see what.", "open/trainer")
        else -> return null
    }
    val body = if (kind == "asked") "Open Brawno to see who and when." else "Open Brawno to see it."
    val plain = Said(general, body, "open/people")
    if (meets == null) return plain

    fun list(all: JSONArray) = (0 until all.length()).map { all.getJSONObject(it) }
    fun starts(meet: JSONObject) = meet.getJSONArray("starts").let { a -> (0 until a.length()).map { a.getJSONArray(it).getLong(0) } }
    fun next(meet: JSONObject) = starts(meet).firstOrNull { it > now - 6 * HOUR }
    fun mine(meet: JSONObject) = meet.getJSONObject("host").getString("id") == me
    fun first(person: JSONObject) = person.optString("name").substringBefore(' ').ifEmpty { "Someone" }
    fun skipped(person: JSONObject) = person.optJSONArray("skipped")?.let { a -> (0 until a.length()).map { a.getLong(it) } }.orEmpty()
    fun own(meet: JSONObject) = list(meet.getJSONArray("people")).firstOrNull { it.getString("id") == me }
    fun page(meet: JSONObject, title: String, body: String = "Open Brawno to see it.") =
        Said(title, body, "open/meet/${meet.getString("id")}")

    val current = list(meets)
    val before = known?.let { list(it).associateBy { m -> m.getString("id") } }.orEmpty()
    val found: List<Said> = when (kind) {
        "asked" -> current.filter { !mine(it) && own(it)?.optString("answer") == "new" }.mapNotNull { meet ->
            next(meet)?.let {
                page(meet, "${first(meet.getJSONObject("host"))} asks you to train, ${moment(it)}", "Open Brawno to answer.")
            }
        }

        "answered" -> current.filter { mine(it) }.flatMap { meet ->
            val old = before[meet.getString("id")] ?: return@flatMap emptyList<Said>()
            val had = list(old.getJSONArray("people")).associateBy { it.getString("id") }
            val at = next(meet) ?: return@flatMap emptyList<Said>()
            list(meet.getJSONArray("people")).mapNotNull { person ->
                val was = had[person.getString("id")]
                val answer = person.getString("answer")
                val out = skipped(person) - was?.let { skipped(it) }.orEmpty().toSet()
                val back = was?.let { skipped(it) }.orEmpty() - skipped(person).toSet()
                val (words, date) = when {
                    out.isNotEmpty() -> "can’t come" to out.first()
                    back.isNotEmpty() -> "is coming" to back.first()
                    answer == was?.optString("answer") -> return@mapNotNull null
                    answer == "yes" -> "is coming" to at
                    answer == "no" -> "can’t come" to at
                    else -> return@mapNotNull null
                }
                page(meet, "${first(person)} $words, ${moment(date)}")
            }
        }

        "changed" -> current.filter { !mine(it) }.mapNotNull { meet ->
            val old = before[meet.getString("id")] ?: return@mapNotNull null
            val at = next(meet) ?: return@mapNotNull null
            val who = first(meet.getJSONObject("host"))
            when {
                old.getInt("version") != meet.getInt("version") -> page(meet, "$who moved the workout to ${moment(at)}")
                old.getInt("plan_version") != meet.getInt("plan_version") -> page(meet, "$who changed the workout, ${moment(at)}")
                else -> null
            }
        }

        "cancelled" -> before.values.filter { !mine(it) }.mapNotNull { old ->
            val meet = current.firstOrNull { it.getString("id") == old.getString("id") }
            if (meet == null && more) return@mapNotNull null
            val gone = starts(old).firstOrNull { it > now && (meet == null || it !in starts(meet)) }
                ?: return@mapNotNull null
            val title = "${first(old.getJSONObject("host"))} cancelled ${moment(gone)}"
            if (meet == null) Said(title, "Your own plan is back.", "open/people") else page(meet, title)
        }

        // Who started is not told: the one of mine that can be started now.
        "started" -> current.mapNotNull { meet ->
            val at = starts(meet).firstOrNull { it > now - 6 * HOUR && it <= now + 24 * HOUR } ?: return@mapNotNull null
            val coming = mine(meet) || own(meet)?.let { it.optString("answer") == "yes" && at !in skipped(it) } == true
            if (coming) page(meet, "The workout of ${moment(at)} has started", "Open Brawno to join.") else null
        }

        else -> emptyList()
    }
    return found.singleOrNull() ?: plain
}
