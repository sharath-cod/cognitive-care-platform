package com.ccp.cognitivecare

import android.os.SystemClock
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.random.Random

private enum class Stage { List, Intro, Play, Done }

@Composable
fun GamesTab(ui: UiState, vm: AppViewModel) {
    var game by remember { mutableStateOf<GameInfo?>(null) }
    var stage by remember { mutableStateOf(Stage.List) }
    var level by remember { mutableIntStateOf(1) }
    var round by remember { mutableIntStateOf(0) } // changes on "play again" so the game restarts fresh
    var outcome by remember { mutableStateOf<GameOutcome?>(null) }

    BackHandler(enabled = stage != Stage.List) { stage = Stage.List; game = null }

    val g = game
    when {
        g == null || stage == Stage.List -> Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Games", style = MaterialTheme.typography.titleLarge)
            Text("Pick a game. There is no time pressure and no wrong way to play.")
            GAMES.forEach { info ->
                Card(Modifier.fillMaxWidth().clickable {
                    game = info; level = vm.level(info.code); stage = Stage.Intro
                }, colors = CardDefaults.cardColors(containerColor = Color.White)) {
                    Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(info.emoji, fontSize = 36.sp)
                        Column(Modifier.padding(start = 16.dp)) {
                            Text(info.title, style = MaterialTheme.typography.titleMedium)
                            Text("Level ${ui.levels[info.code] ?: 1} of 5", color = Color.Gray)
                        }
                    }
                }
            }
        }

        stage == Stage.Intro -> Column(Modifier.fillMaxSize().padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(g.emoji, fontSize = 64.sp, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
            Text(g.title, style = MaterialTheme.typography.titleLarge)
            Text(g.help, style = MaterialTheme.typography.bodyLarge)
            Text("Level $level of 5", color = Color.Gray)
            Button(onClick = { round++; stage = Stage.Play }, modifier = Modifier.fillMaxWidth().height(64.dp)) { Text("Start", fontSize = 24.sp) }
            TextButton(onClick = { stage = Stage.List; game = null }) { Text("Back") }
        }

        stage == Stage.Play -> {
            val finish: (GameOutcome) -> Unit = { o -> vm.recordGame(o); outcome = o; stage = Stage.Done }
            androidx.compose.runtime.key(round) {
                when (g.code) {
                    GameCodes.MEMORY -> MemoryPlay(level, finish)
                    GameCodes.ATTENTION -> AttentionPlay(level, finish)
                    else -> QuizPlay(g.code, level, finish)
                }
            }
        }

        else -> {
            val o = outcome
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text("Well done!", style = MaterialTheme.typography.titleLarge)
                if (o != null) Text("You got ${o.correct} out of ${o.total}.", style = MaterialTheme.typography.titleMedium)
                Text("Thank you for playing. Games are for enjoyment; the numbers are not medical results.")
                Button(onClick = { level = vm.level(g.code); round++; stage = Stage.Play }, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text("Play again") }
                OutlinedButton(onClick = { stage = Stage.List; game = null }, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text("Back to games") }
            }
        }
    }
}

// ------------------------------------------------------------------ memory matching
@Composable
private fun MemoryPlay(level: Int, onDone: (GameOutcome) -> Unit) {
    val game = remember { MemoryMatchGame(level) }
    val started = remember { Time.nowIso() }
    var preview by remember { mutableStateOf(true) }
    var last by remember { mutableLongStateOf(SystemClock.elapsedRealtime()) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) { delay(2500); preview = false; last = SystemClock.elapsedRealtime() }
    val cols = if (game.cards.size <= 6) 3 else 4

    Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(if (preview) "Look at the cards…" else "Pairs found: ${game.matches} of ${game.pairCount}", style = MaterialTheme.typography.titleMedium)
        LazyVerticalGrid(GridCells.Fixed(cols), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            itemsIndexed(game.cards) { i, symbol ->
                val up = preview || game.isFaceUp(i)
                Box(
                    Modifier.aspectRatio(1f).clip(RoundedCornerShape(14.dp))
                        .background(if (game.matched[i]) Color(0xFFC8E6C9) else if (up) Color.White else MaterialTheme.colorScheme.primary)
                        .clickable(enabled = !preview) {
                            val now = SystemClock.elapsedRealtime()
                            val res = game.flip(i, (now - last).toInt())
                            last = now
                            if (res == FlipOutcome.MISMATCH) scope.launch { delay(1000); game.resolveMismatch() }
                            if (game.isComplete) scope.launch {
                                delay(700)
                                onDone(GameOutcome(GameCodes.MEMORY, level, started, Time.nowIso(),
                                    game.matches, game.matches + game.errors, game.errors, game.avgResponseMs))
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) { Text(if (up) symbol else "?", fontSize = 36.sp, color = if (up) Color.Black else Color.White) }
            }
        }
    }
}

// ------------------------------------------------------------------ multiple choice games
@Composable
private fun QuizPlay(code: String, level: Int, onDone: (GameOutcome) -> Unit) {
    val questions = remember { QuizFactory.build(code, level) }
    val started = remember { Time.nowIso() }
    var index by remember { mutableIntStateOf(0) }
    var picked by remember { mutableStateOf<Int?>(null) }
    var correct by remember { mutableIntStateOf(0) }
    var qStart by remember { mutableLongStateOf(SystemClock.elapsedRealtime()) }
    val times = remember { mutableListOf<Long>() }
    if (questions.isEmpty()) return
    val q = questions[index]

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Question ${index + 1} of ${questions.size}", color = Color.Gray)
        Text(q.prompt, fontSize = 26.sp, lineHeight = 36.sp)
        q.options.forEachIndexed { i, opt ->
            val p = picked
            val colour = when {
                p == null -> MaterialTheme.colorScheme.primary
                i == q.answer -> Color(0xFF2E7D32)
                i == p -> Color(0xFFC62828)
                else -> Color.Gray
            }
            Button(
                onClick = {
                    if (picked == null) {
                        picked = i
                        times += SystemClock.elapsedRealtime() - qStart
                        if (i == q.answer) correct++
                    }
                },
                colors = ButtonDefaults.buttonColors(containerColor = colour, disabledContainerColor = colour),
                modifier = Modifier.fillMaxWidth().height(64.dp),
            ) { Text(opt, fontSize = 22.sp) }
        }
        if (picked != null) {
            Text(if (picked == q.answer) "Correct!" else "Not quite. The answer is ${q.options[q.answer]}.", style = MaterialTheme.typography.titleMedium)
            Button(onClick = {
                if (index == questions.size - 1) {
                    onDone(GameOutcome(code, level, started, Time.nowIso(), correct, questions.size,
                        questions.size - correct, times.average()))
                } else {
                    index++; picked = null; qStart = SystemClock.elapsedRealtime()
                }
            }, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text(if (index == questions.size - 1) "Finish" else "Next", fontSize = 22.sp) }
        }
    }
}

// ------------------------------------------------------------------ attention training
private const val TARGET = "\u2B50"
private val DISTRACTORS = listOf("\uD83D\uDD3A", "\u2B1B", "\uD83D\uDD36", "\uD83D\uDFE6")

@Composable
private fun AttentionPlay(level: Int, onDone: (GameOutcome) -> Unit) {
    val rounds = 12
    val started = remember { Time.nowIso() }
    var round by remember { mutableIntStateOf(0) }
    var symbol by remember { mutableStateOf<String?>(null) }
    var tapped by remember { mutableStateOf(false) }
    var shownAt by remember { mutableLongStateOf(0L) }
    val hitTimes = remember { mutableListOf<Long>() }
    var correct by remember { mutableIntStateOf(0) }
    var errors by remember { mutableIntStateOf(0) }
    val showMs = (2800 - (level - 1) * 400).toLong() // higher level = shorter display

    LaunchedEffect(Unit) {
        delay(1000)
        repeat(rounds) { r ->
            round = r + 1
            val isTarget = Random.nextFloat() < 0.4f
            tapped = false
            symbol = if (isTarget) TARGET else DISTRACTORS.random()
            shownAt = SystemClock.elapsedRealtime()
            delay(showMs)
            if ((isTarget && tapped) || (!isTarget && !tapped)) correct++ else errors++
            symbol = null
            delay(700)
        }
        onDone(GameOutcome(GameCodes.ATTENTION, level, started, Time.nowIso(), correct, rounds, errors,
            if (hitTimes.isEmpty()) null else hitTimes.average()))
    }

    Column(Modifier.fillMaxSize().padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text("Tap the button only when you see the star ($TARGET)", style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
        Text("Round $round of $rounds", color = Color.Gray)
        Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) { Text(symbol ?: "", fontSize = 120.sp) }
        Button(
            onClick = {
                if (symbol != null && !tapped) {
                    tapped = true
                    if (symbol == TARGET) hitTimes += SystemClock.elapsedRealtime() - shownAt
                }
            },
            modifier = Modifier.fillMaxWidth().height(110.dp),
        ) { Text("TAP", fontSize = 36.sp) }
    }
}
