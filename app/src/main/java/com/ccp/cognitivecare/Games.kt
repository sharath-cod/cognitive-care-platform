package com.ccp.cognitivecare

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.TextStyle
import java.util.Locale
import kotlin.random.Random

object GameCodes {
    const val MEMORY = "memory_matching"
    const val PATTERN = "pattern_recognition"
    const val WORDS = "word_association"
    const val NUMBERS = "number_sequence"
    const val ATTENTION = "attention_training"
    const val ORIENTATION = "orientation"
}

data class GameInfo(val code: String, val title: String, val emoji: String, val help: String)

/** Picture Recognition (the 7th backend game) needs photo assets and is not in this app yet. */
val GAMES = listOf(
    GameInfo(GameCodes.MEMORY, "Memory Matching", "\uD83C\uDCCF", "Turn over cards and find the matching pairs."),
    GameInfo(GameCodes.NUMBERS, "Number Sequence", "\uD83D\uDD22", "Find the number that comes next."),
    GameInfo(GameCodes.PATTERN, "Pattern Recognition", "\uD83D\uDD34", "Find the shape that continues the pattern."),
    GameInfo(GameCodes.WORDS, "Word Association", "\uD83D\uDCDD", "Pick the word that goes together."),
    GameInfo(GameCodes.ATTENTION, "Attention Training", "\u2B50", "Tap only when you see the star."),
    GameInfo(GameCodes.ORIENTATION, "Today and Around Me", "\uD83D\uDCC5", "The day, the month and the time of day."),
)

// ------------------------------------------------------------------ multiple-choice games
data class QuizQuestion(val prompt: String, val options: List<String>, val answer: Int)

private fun makeQuestion(prompt: String, correct: String, wrong: List<String>, rnd: Random): QuizQuestion {
    val opts = (listOf(correct) + wrong.filter { it != correct }.distinct().take(3)).shuffled(rnd)
    return QuizQuestion(prompt, opts, opts.indexOf(correct))
}

object QuizFactory {
    fun build(code: String, difficulty: Int, count: Int = 5, rnd: Random = Random.Default): List<QuizQuestion> =
        when (code) {
            GameCodes.NUMBERS -> List(count) { numbers(difficulty, rnd) }
            GameCodes.PATTERN -> List(count) { pattern(difficulty, rnd) }
            GameCodes.WORDS -> words(count, rnd)
            GameCodes.ORIENTATION -> orientation(minOf(count, 4), rnd)
            else -> emptyList()
        }

    private fun numbers(d: Int, rnd: Random): QuizQuestion {
        val doubling = d >= 4 && rnd.nextBoolean()
        val terms: List<Int>
        val next: Int
        val deltas: List<Int>
        if (doubling) {
            val s = rnd.nextInt(1, 4)
            terms = List(4) { s shl it }
            next = s shl 4
            deltas = listOf(s, -s, s * 2, -s * 2, 1, -1)
        } else {
            val step = rnd.nextInt(1, 2 + d)
            val down = d >= 3 && rnd.nextBoolean()
            val signed = if (down) -step else step
            val start = if (down) rnd.nextInt(30, 70) else rnd.nextInt(1, 10 + d * 5)
            terms = List(4) { start + it * signed }
            next = start + 4 * signed
            deltas = listOf(1, -1, step, -step, 2, -2, 3, -3)
        }
        val wrong = deltas.map { next + it }.distinct().filter { it != next }.map { it.toString() }
        return makeQuestion("What number comes next?\n\n${terms.joinToString(",  ")},  ?", next.toString(), wrong, rnd)
    }

    private val SHAPES = listOf("\uD83D\uDD34", "\uD83D\uDD35", "\uD83D\uDFE2", "\uD83D\uDFE1", "\u2B50", "\uD83D\uDD37")

    private fun pattern(d: Int, rnd: Random): QuizQuestion {
        val unitLen = if (d <= 2) 2 else 3
        val unit = SHAPES.shuffled(rnd).take(unitLen)
        val shown = unitLen * 2 + (unitLen - 1)
        val seq = List(shown) { unit[it % unitLen] }
        val correct = unit[shown % unitLen]
        val wrong = SHAPES.filter { it != correct }.shuffled(rnd)
        return makeQuestion("Which one comes next?\n\n${seq.joinToString("  ")}  ?", correct, wrong, rnd)
    }

    private data class Assoc(val word: String, val answer: String, val others: List<String>)

    private val BANK = listOf(
        Assoc("Bread", "Butter", listOf("Shoe", "Cloud", "Pencil")),
        Assoc("Doctor", "Hospital", listOf("Kitchen", "Market", "River")),
        Assoc("Rain", "Umbrella", listOf("Spoon", "Chair", "Mirror")),
        Assoc("Key", "Lock", listOf("Cup", "Flower", "Blanket")),
        Assoc("Sun", "Day", listOf("Door", "Plate", "Bicycle")),
        Assoc("Tea", "Cup", listOf("Hammer", "Shirt", "Stone")),
        Assoc("Shoe", "Foot", listOf("Hand", "Head", "Ear")),
        Assoc("Moon", "Night", listOf("Lunch", "Winter", "Garden")),
        Assoc("Bed", "Sleep", listOf("Run", "Cook", "Swim")),
        Assoc("Teacher", "School", listOf("Farm", "Bank", "Station")),
        Assoc("Clock", "Time", listOf("Water", "Colour", "Salt")),
        Assoc("Hen", "Egg", listOf("Milk", "Wool", "Honey")),
    )

    private fun words(count: Int, rnd: Random): List<QuizQuestion> =
        BANK.shuffled(rnd).take(count).map { a ->
            makeQuestion("Which word goes best with\n\n\"${a.word}\"?", a.answer, a.others, rnd)
        }

    private fun orientation(count: Int, rnd: Random): List<QuizQuestion> {
        val today = LocalDate.now()
        val days = java.time.DayOfWeek.values().map { it.getDisplayName(TextStyle.FULL, Locale.getDefault()) }
        val months = java.time.Month.values().map { it.getDisplayName(TextStyle.FULL, Locale.getDefault()) }
        val hour = LocalTime.now().hour
        val partOfDay = when {
            hour in 5..11 -> "Morning"
            hour in 12..16 -> "Afternoon"
            hour in 17..20 -> "Evening"
            else -> "Night"
        }
        val qs = listOf(
            makeQuestion("What day of the week is it today?",
                today.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.getDefault()), days.shuffled(rnd), rnd),
            makeQuestion("Which month is it now?",
                today.month.getDisplayName(TextStyle.FULL, Locale.getDefault()), months.shuffled(rnd), rnd),
            makeQuestion("Which year is it?", today.year.toString(),
                listOf(today.year - 1, today.year + 1, today.year - 2).map { it.toString() }, rnd),
            makeQuestion("Is it morning, afternoon, evening or night right now?", partOfDay,
                listOf("Morning", "Afternoon", "Evening", "Night"), rnd),
        )
        return qs.shuffled(rnd).take(count)
    }
}

// ------------------------------------------------------------------ memory matching
enum class FlipOutcome { IGNORED, FIRST, MATCH, MISMATCH }

/** Cards are flipped two at a time. After a mismatch the UI shows both for a moment, then calls [resolveMismatch]. */
class MemoryMatchGame(val difficulty: Int, rnd: Random = Random.Default) {
    val pairCount = 2 + difficulty // level 1..5 -> 3..7 pairs
    val cards: List<String>
    val matched = mutableStateListOf<Boolean>()
    var first by mutableStateOf<Int?>(null); private set
    var second by mutableStateOf<Int?>(null); private set
    var matches by mutableIntStateOf(0); private set
    var errors by mutableIntStateOf(0); private set
    private val times = mutableListOf<Int>()

    init {
        val pool = SYMBOLS.shuffled(rnd).take(pairCount)
        cards = (pool + pool).shuffled(rnd)
        repeat(cards.size) { matched.add(false) }
    }

    val isComplete: Boolean get() = matches == pairCount
    val pendingMismatch: Boolean get() = second != null
    val avgResponseMs: Double? get() = if (times.isEmpty()) null else times.average()
    fun isFaceUp(i: Int) = matched[i] || i == first || i == second

    fun flip(i: Int, responseMs: Int): FlipOutcome {
        if (pendingMismatch || matched[i] || i == first) return FlipOutcome.IGNORED
        times += responseMs
        val f = first
        if (f == null) { first = i; return FlipOutcome.FIRST }
        return if (cards[f] == cards[i]) {
            matched[f] = true; matched[i] = true; first = null; matches++
            FlipOutcome.MATCH
        } else {
            second = i; errors++
            FlipOutcome.MISMATCH
        }
    }

    fun resolveMismatch() { first = null; second = null }

    companion object {
        private val SYMBOLS = listOf(
            "\uD83C\uDF4E", "\uD83D\uDD11", "\u23F0", "\uD83C\uDF33", "\uD83D\uDE97",
            "\uD83C\uDFE0", "\uD83D\uDC15", "\uD83D\uDC26", "\uD83D\uDCD6", "\u2615",
        )
    }
}
