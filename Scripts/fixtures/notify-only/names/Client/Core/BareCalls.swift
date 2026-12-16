// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Every C function the client may not call, called and kept bare, one to a line, for the self-test of Scripts/check-
// notify-only: each line must give exactly the finding it marks, with the name as its text, so that a name taken out of
// a list, or a pattern made narrower, is noticed. This file is never built: no target or package includes
// Scripts/fixtures.

import Darwin

func calls0() {
    _ = open(0)  // expect: io=open(
    let kept = (open)  // expect: io=open
    _ = read(0)  // expect: io=read(
    let kept = (read)  // expect: io=read
    _ = write(0)  // expect: io=write(
    let kept = (write)  // expect: io=write
    _ = close(0)  // expect: io=close(
    let kept = (close)  // expect: io=close
    _ = rename(0)  // expect: io=rename(
    let kept = (rename)  // expect: io=rename
    _ = mkdir(0)  // expect: io=mkdir(
    let kept = (mkdir)  // expect: io=mkdir
    _ = stat(0)  // expect: io=stat(
    let kept = (stat)  // expect: io=stat
    _ = access(0)  // expect: io=access(
    let kept = (access)  // expect: io=access
    _ = link(0)  // expect: io=link(
    let kept = (link)  // expect: io=link
    _ = remove(0)  // expect: io=remove(
    let kept = (remove)  // expect: io=remove
}

func calls1() {
    _ = creat(0)  // expect: io=creat(
    let kept = (creat)  // expect: io=creat
    _ = dup(0)  // expect: io=dup(
    let kept = (dup)  // expect: io=dup
    _ = pipe(0)  // expect: io=pipe(
    let kept = (pipe)  // expect: io=pipe
    _ = socket(0)  // expect: network=socket(
    let kept = (socket)  // expect: network=socket
    _ = connect(0)  // expect: network=connect(
    let kept = (connect)  // expect: network=connect
    _ = bind(0)  // expect: network=bind(
    let kept = (bind)  // expect: network=bind
    _ = listen(0)  // expect: network=listen(
    let kept = (listen)  // expect: network=listen
    _ = accept(0)  // expect: network=accept(
    let kept = (accept)  // expect: network=accept
    _ = send(0)  // expect: network=send(
    let kept = (send)  // expect: network=send
    _ = recv(0)  // expect: network=recv(
    let kept = (recv)  // expect: network=recv
}

func calls2() {
    _ = shutdown(0)  // expect: network=shutdown(
    let kept = (shutdown)  // expect: network=shutdown
    _ = signal(0)  // expect: signal=signal(
    let kept = (signal)  // expect: signal=signal
    _ = wait(0)  // expect: hold=wait(
    let kept = (wait)  // expect: hold=wait
    _ = pause(0)  // expect: hold=pause(
    let kept = (pause)  // expect: hold=pause
    _ = poll(0)  // expect: hold=poll(
    let kept = (poll)  // expect: hold=poll
    _ = select(0)  // expect: hold=select(
    let kept = (select)  // expect: hold=select
    _ = print(0)  // expect: log=print(
    let kept = (print)  // expect: log=print
    _ = dump(0)  // expect: log=dump(
    let kept = (dump)  // expect: log=dump
    _ = puts(0)  // expect: log=puts(
    let kept = (puts)  // expect: log=puts
}
