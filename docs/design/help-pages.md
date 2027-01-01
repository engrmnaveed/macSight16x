# The help pages

What 16x Sight says in its help (M6-04), word for word. The pages are part of the app, so reading them needs no network. The words are proposals for the copy guide. “16x Sight Help” in the Help menu (Command-?) and in the menu bar item's menu opens the same window.

The second part of this document is what the code has: `HelpDocumentTests` compares the two, so a sentence is changed in the code and here together. How the pages are made, and where each number in them comes from, is in [views.md](../engineering/views.md) §21.

**What stands behind a sentence in square brackets** is the part of Sight that it waits for. A copy of Sight that lacks the part does not say the sentence. A heading with nothing left under it is not shown, and neither is a page with nothing left on it.

| In brackets | The part |
|---|---|
| looks | Sight looks at connections and at the programs behind them, on a live day |
| now | The section Now in the window |
| first run | The first run's window, with the switch for updates |
| updates | An address to ask for updates, which only a release has. A copy built from source has none |
| in place | The release runs where it can be updated. Until it is moved there, the page gives the same instruction as Settings and names what a check sends without giving a schedule |
| proxies and VPNs | A trial, on a Mac, of what a look shows of a proxy and of a VPN ([sampling.md](../engineering/connections/sampling.md) §8). Until then no copy says it |
| privacy and data | The tab of that name in Settings |
| uninstall | The uninstall, in Settings, under Advanced |

**The copy guide's rules hold** ([copy-guide.md](copy-guide.md) §1), and four more:
- No date and no version, since a person can keep one copy for years.
- Nothing is promised for a later version.
- A sentence that another screen says too is that screen's own, word for word.
- A program *was connected to* a place. Sight sees that the two are connected, and not which of them began it.

<!-- The pages, as the code has them: HelpDocumentTests holds this part to it. -->

## 16x Sight Help

What Sight shows, what it can't, and what leaves this Mac.

These pages are part of the app. Reading them needs no network.

### What Sight shows

*The menu bar, Glance and the window, part by part.*

Sight lives in the menu bar.

Sight shows your Mac's vitals, and where your apps and agents connect. [looks]

It only looks. It can't stop a connection, a program or an agent.

#### The meter

The small grid in the menu bar is the meter. The page “Reading the meter” says what its cells mean.

Click it to open Glance. Right-click it, or Control-click it, for a menu.

#### Glance

At the top are tiles for CPU, Memory, Network and Battery. A Mac with no battery has “Disk free” in the last place.

Click a tile to see its last hour. CPU, Memory, Disk and Battery also list the apps that use the most right now.

Network shows the traffic of the whole Mac, not of each app.

In the CPU list, “Not in this list” is the part of the CPU in use that Sight can't put down to any process. Some processes can't be measured, and some start and end between updates.

Under “Running now” are agents that are running, and what each is connected to. Click one to see its addresses. If there are more than fit, the others are in the window, under Agents. [looks]

Below them are the other apps that are online. [looks]

#### The window

Click “Open 16x Sight” in Glance for the window. Its sections are at the side.

#### Now

What is running and what it's connected to, as Sight last saw it. [looks, now]

#### Activity

The day as a list, hour by hour: which program was connected to what. Open a line to see the addresses and the times. [looks]

If Sight wasn't running, or wasn't looking for a while, the list says from when to when. [looks]

#### Agents

The AI agents Sight recognizes, and their sessions. A session's page shows the folder it ran in, and what the agent and the tools it ran were connected to. [looks]

Sight recognizes agents by a list that comes with the app. An agent that isn't on the list isn't shown as one. [looks]

#### Network

The programs that were connected today, each with its addresses. [looks]

“This Mac only” names the programs that were connected to another program on this Mac. [looks]

For an app on your list of browsers it says “Not kept”. Sight doesn't keep what that app is connected to, unless an agent opened it. [looks]

#### System

This Mac's vitals, over the last hour or over days. Click CPU for more about it.

Press Command-plus for more detail here, and Command-minus for less. The other sections have one level of detail.

“Could not be read” counts the processes Sight couldn't measure.

### Reading the meter

*What the rows and their cells mean.*

The meter has 4 rows of 4 cells. The more cells are lit in a row, the more is going on there.

- **CPU**: 1 cell up to 25% of the CPU in use, 2 up to 50%, 3 up to 75%, and 4 above that.

- **Memory**: 1 cell below 50% of the memory in use, and 2 from there. 3 when macOS says that memory pressure is elevated, and 4 when it's high.

- **Network**: What the whole Mac sends and receives, measured against the busiest moment of the last hour. Each cell stands for several times as much as the one before it. 4 cells don't mean that the connection is full.

- **Agents**: 1 cell for each agent that is running. 4 cells mean 4 or more. [looks]

#### Good to know

A row with no cells lit is at or near zero, or has no reading. The meter looks the same for both. Glance says which it is.

Small changes wait for a second reading, so the meter doesn't flicker.

In a quiet hour the network row is measured against 100 KB/s. At 1.0 KB/s or less it has no cells, and above about 32 KB/s it has all 4.

A full row isn't a fault.

You can put the rows in another order, turn rows off, and choose how often the meter changes. That's in Settings, under Menu bar.

### What Sight can't see

*What a look at this Mac leaves out.*

Sight needs no permission. Every few seconds it asks macOS which of your programs are connected, and to which addresses. This page says what it can't see that way. [looks]

#### Names

Sight shows the address a program is connected to. It can't see the name the program asked for, such as the name of a website. [looks]

#### Amounts

Sight can't see the amount sent or received over a connection, or by any one app. Its figures for the network are for the whole Mac.

#### What was said

Sight never sees what goes over a connection.

#### Short connections

A connection that opens and closes between two looks isn't seen. Sight looks every 5 seconds, and every second while a page that lists connections is open. At 5 seconds, most connections that last only a second are missed. [looks]

#### Short programs

Sight isn't told when a program starts or ends. It finds out at its next look, so a program that comes and goes between two looks isn't seen. The programs that a recognized agent starts are looked at as they start. Even there, a very short one can be missed. [looks]

#### Other accounts

Sight can't see the connections of programs in other accounts on this Mac. Many of macOS's own services run in such accounts. macOS looks up names for programs in a service of its own, so Sight doesn't see those lookups either. [looks]

#### Permissions

Sight can't see which permissions your apps have, such as the microphone, your files or control of your Mac.

#### Stopping

Sight can't stop, hold or pause a connection. It only shows it. [looks]

#### Who started it

macOS doesn't tell Sight which side opened a connection. Sight works it out, and can be wrong. [looks]

#### Proxies and VPNs

Behind a proxy, the address Sight shows is the proxy's. A VPN's own connection can be one that Sight doesn't see. [looks, proxies and VPNs]

#### Times it didn't look

Sight sees nothing while it isn't running, or while your Mac sleeps. It doesn't fill the time in afterwards. It says that it wasn't looking. [looks]

So a page with nothing on it means that Sight saw nothing. It doesn't mean that nothing happened. [looks]

### What a program can still do

*Why seeing is not the same as stopping.*

Sight shows. It doesn't hold anything back. These are things a program or an agent can do that Sight shows only in part, or not at all.

#### Send your data to a place you know

Sight can show that a program was connected to an address. It can't tell what was sent, or whether that was what you wanted. [looks]

#### Share an address with something else

Many services can be behind one address. Programs that are connected to the same address may be using different services, and Sight can't tell. [looks]

#### Act through another program

An agent can use something that has access of its own: a browser that is open already, an app that does what it's asked, or a service on the internet that does the work there. Sight then shows the other program and not the agent, or nothing at all. If the agent itself runs a tool that is signed in to a service, Sight shows that as the agent's, but not what the tool did there. [looks]

#### Go under another app's name

Some apps can be made to run code that isn't theirs. Sight shows that code's connections as the app's. [looks]

#### Be too quick to place

Sight works out who started a program from what is running when it looks. If the one that started it has ended by then, the program can be shown without its agent. [looks]

#### Delete its own file

If a program deletes its own file before Sight first looks at it, Sight can't tell which program it is. What it was connected to is then not kept, unless a recognized agent started it: it could be a browser. If it deletes the file later, Sight still knows which program it is. But if it then starts a copy of itself, Sight can't tell what that copy is. A running program can also turn into a different one. If that one is made to look the same, Sight can go on showing the first one's name. [looks]

#### Do harm without a connection

Deleting files or changing code needs no network. Sight doesn't watch for it.

#### Use what you've let it use

If you've let an app control your Mac or read your files, Sight doesn't show that it can, or what it does with it.

#### Read or change what Sight recorded

Most programs that run in your account can read what Sight recorded, and can change or delete it. They can also quit Sight.

### What leaves this Mac

*What Sight asks of other computers, and what it never sends.*

No accounts, no telemetry, no advertising.

Sight never sends what it records.

#### A check for updates

Once a day. A check says which version of Sight you have, and nothing else about this Mac. The server also sees your internet address, as any server does. [updates, in place]

It also sees when a check came, and can tell roughly which version of macOS you have. [updates]

The check goes to {the update address}. [updates, in place]

The first check comes after Sight has shown you the switch for it, unless you ask for one sooner. [first run, updates, in place]

You can turn it off in Settings, under General. Then Sight checks only when you ask. [updates, in place]

Whoever runs the update address can hold a new version back. Sight then finds none, and can't tell that from there being no new version. [updates]

You can compare for yourself: the download page has the newest version that is out. [updates]

Button: “Open the download page” [updates]

#### An update you ask for

Sight downloads it when you choose to update. The server it comes from sees your internet address too. [updates, in place]

#### Other requests

Nothing else. [updates, in place]

The lists Sight recognizes agents and browsers by come with the app. Sight doesn't fetch newer ones. They come with a new version of Sight. [looks]

A page that you open from Sight, such as its source code, opens in your browser. What your browser sends is between it and that site.

Sight's own connections are in view, as any other app's are. A check for updates is short, so it can be missed. [looks, updates, in place]

### What Sight keeps

*What is stored, where, and for how long.*

Sight keeps its record on this Mac, in your Library folder. Each account on this Mac has its own.

`~/Library/Application Support/{the app's identifier}`

Its files are set so that only your account can open them. An administrator can get around that. Sight doesn't encrypt them. If FileVault is on, they're encrypted with the rest of the disk.

#### How long Sight keeps things

- **2 days**: This Mac's vitals, minute by minute.

- **30 days**: Each connection Sight saw: which program, what it was connected to, and when. The folder each agent's session ran in. When Sight first and last saw that a program was connected to a place, counted from the last time. [looks]

- **31 days**: How many of each program's connections Sight saw, minute by minute, and what the program was connected to. Where the program of each agent's session is on this Mac. This Mac's vitals, every quarter of an hour. [looks]

- **1 year**: How many of each program's connections Sight saw, hour by hour, and never an address. Agents' sessions. This Mac's vitals, by the hour after 31 days. When Sight was looking. [looks]

- **Not stored**: What the apps on your list of browsers are connected to, unless an agent opened them. Sight holds it in memory for up to 10 min after a connection ends. If Sight doesn't recognize a browser in time, an address can still be stored. [looks]

#### When things stay longer

Sight clears out what is past its time once a day, while it runs. If Sight is seldom open, things stay longer.

It never does so in the first 15 min after it starts. Where Sight never runs that long at a time, nothing is cleared out, however old it is.

If Sight runs at least once a week, for longer than that, a connection goes the first day it runs after the 30 days are over. [looks]

If Sight is off for more than 8 days at a time, connections can stay for up to 56 days and the longest time it was off. After a year off, those from before are gone after about 2 weeks of daily use. [looks]

All of this goes by your Mac's clock.

#### Browsers

Sight treats an app as a browser if it's on Sight's own list, if it's your default browser, or if you add it in Settings, under Privacy and data. [looks, privacy and data]

When an app joins the browsers, Sight clears what it was connected to before, unless an agent opened it. That can't be undone. It's so too if you make an app your default browser by mistake and change it back. [looks, privacy and data]

#### Delete everything

The button is in Settings, under Privacy and data. [privacy and data]

Deletes what Sight recorded for this account: what each program was connected to and when, agents' sessions, and this Mac's vitals. Your settings and your list of browsers stay. This can't be undone. [privacy and data]

Sight also keeps the time you did this, and a count of how many changes it has ever recorded. The count says nothing of what they were. [privacy and data]

A backup made earlier may still have a copy. An SSD can hold on to old data until it needs the room, and Sight can't clear it there. With FileVault on, that data is encrypted. [privacy and data]

### Removing Sight

*What goes, what stays, and where it is.*

In Settings, under Advanced, choose “Uninstall 16x Sight…”. Sight asks before it does anything. [uninstall]

The app moves to the Trash. [uninstall]

Its settings are deleted, and it no longer opens at login. [uninstall]

What it recorded is yours to delete or keep: what each program was connected to and when, agents' sessions, and this Mac's vitals. [uninstall]

Other accounts on this Mac lose the app too. What Sight recorded for them stays. [uninstall]

#### Your choice

- **Uninstall and delete the data**: This can't be undone. A backup made earlier may still have a copy. [uninstall]

- **Uninstall and keep the data**: It stays in your Library folder, and Sight finds it if you install it again. Until then nothing in it is deleted, however old it gets. [uninstall]

#### Good to know

If an update is on its way when you uninstall, it's canceled first. If it's being installed already, Sight asks you to try again when it has finished. [updates, uninstall]

System Settings may still list Sight for a while, under Menu Bar and Login Items & Extensions. An app can't remove those lines. [uninstall]

#### If you only move the app to the Trash

Sight's settings and what it recorded stay on this Mac.

To remove them as well, uninstall from Sight's settings while the app is still there. [uninstall]

If the app is gone already, you can delete these yourself. The first is what Sight recorded, the others are its settings and what macOS kept for it. Some may not be there.

`~/Library/Application Support/{the app's identifier}`

`~/Library/Caches/{the app's identifier}`

`~/Library/HTTPStorages/{the app's identifier}`

`~/Library/HTTPStorages/{the app's identifier}.binarycookies`

`~/Library/Saved Application State/{the app's identifier}.savedState`

`~/Library/Preferences/{the app's identifier}.plist`

### Under the list of pages

16x Sight is free and open source. It's made and maintained by Muhammad Naveed and affiliated with 16xBrains.

### What VoiceOver calls the list

Pages

### Said only without a part

- Without “looks”: Sight can't stop, hold or pause a connection.
- Without “looks”: This Mac's vitals, every quarter of an hour.
- Without “looks”: This Mac's vitals, hour by hour.
- Without “updates”: This copy was built from source, so it doesn't check for updates.
- Without “updates”: Nothing.
- Without “in place”: Move Sight to Applications first.
- Without “in place”: Sight's version, to {the update address}. The server also sees your internet address, as any server does.
- Without “in place”: Nothing.

<!-- The end of that part. -->
