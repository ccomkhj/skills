# Reply: someone asked, or an alert fired

They have the context, so repeating it only buries the answer.

## Answer

```
> [their question, quoted]
[direct answer, then the reason if it isn't obvious]
```

- Several questions: quote and answer each in turn.
- One question in a short thread: skip the quote.
- Longer than about 8 lines: open with `In short:` and one sentence.
- Not known yet: say so, and when you will know.

## Alert triage

2 to 6 lines, no headings: verdict, reason, customer impact, next step. Say whether
customer success needs to tell the customer, because that is what they will ask.

## Examples

```
> Does the export include archived products?
No, only active ones. Archived products have no forecast, so their rows would be empty.

> Can we add them for one customer?
Yes, it's a setting. I can switch it on today if you give me the name.
```

```
No issue, it was a timeout. The nightly job retried and finished at 04:10.
Data is complete, so no need to tell the customer.
I'll raise the timeout if it happens again this week.
```
