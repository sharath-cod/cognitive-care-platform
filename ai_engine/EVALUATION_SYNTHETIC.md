# Synthetic behaviour check of baseline_v1

**This uses simulated players only. It says nothing about clinical accuracy.** It checks that the rules behave as designed. Real-world performance is unknown and must be measured with consented, labelled, clinically reviewed data before any claim is made.

500 simulated players per scenario, fixed random seed, default thresholds.

| Scenario | Flagged | No change noted | Not enough data |
|---|---|---|---|
| No real change (should NOT be flagged) | 2.2% | 93.6% | 4.2% |
| Bad first week only, then normal (should NOT be flagged) | 2.6% | 95.2% | 2.2% |
| Moved to harder game levels, same skill (should NOT be flagged) | 2.6% | 95.2% | 2.2% |
| Right answers 12-25 points lower for 2 weeks (should be flagged) | 89.8% | 6.4% | 3.8% |
| Answers 30-60% slower for 2 weeks (should be flagged) | 80.4% | 17.2% | 2.4% |
| Plays on 60% fewer days for 2 weeks (should be flagged) | 66.4% | 15.0% | 18.6% |

Reading the table: for the first three rows a LOW 'Flagged' share is good (few false alarms); for the last three rows a HIGH share is good (changes noticed). 'Not enough data' players are neither.

Regenerate with `python ai_engine/evaluate_synthetic.py`.
