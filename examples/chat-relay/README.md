# chat-relay

A WebSocket chat room in one binary. Open it in a few browser tabs, or talk to it from the
terminal with the same binary.

Every connection gets a thread of its own, through `go-http`'s handler and `go-websocket`'s
`accept`. The room is an `MVar` holding everyone's connection: joining and leaving change it with
`modifyMVar_`, inside `bracket_`, so a connection that breaks still leaves. A message goes out to
everyone else with `forConcurrently_`, so one slow reader doesn't hold up the others.

The terminal client `dial`s, prints what comes in on a `forkIO`'d thread, and sends each line you
type from `Stdio.readChunk`.

## Running it

You need [googoo](https://github.com/i-am-the-slime/iris-go-backend) and Go 1.27:

```bash
cd examples/chat-relay
googoo run
```

Then open http://localhost:8080 in two tabs, or, in two more terminals:

```bash
googoo run -- client ws://localhost:8080/chat Ada
googoo run -- client ws://localhost:8080/chat Bo
```

## Sample output

The relay:

```
relaying on :8080, open http://localhost:8080
Ada joined
Bo joined
Ada: moin, who's here?
Bo: me, Bo
Ada: bye then
Ada left
Bo left
```

What Bo saw:

```
Ada joined
Ada: moin, who's here?
Ada: bye then
Ada left
```
