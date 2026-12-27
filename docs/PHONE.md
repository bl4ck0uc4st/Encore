# Send links from your phone

Find something on your phone, send it to your Mac, and watch it download.

## Set it up

1. In Encore on your Mac, click **From your phone** in the sidebar and turn it on.
2. Put your phone on the same Wi-Fi as your Mac, scan the code with its camera and open the page.
3. Keep the page on your Home Screen. You only scan once.

Paste a link from YouTube, Instagram or Spotify there, choose Video or Audio, and tap Send. Encore saves it with your usual quality, format and folder. Playlists, albums, channels and posts with several videos open in Encore's window so you can pick what to save. An Instagram post opens with your Video or Audio choice. A link to a specific photo or a missing item won't start a download. Send the whole post to pick a video from it.

Send several Instagram posts together and Encore numbers them in the order sent. Tap **Open on Mac** beside any recent multi-video post to choose from it again. This opens the post with the original Video or Audio choice. It won't start a download.

Your Mac has to be awake, with Encore open and on the same Wi-Fi as your phone. A Mac on a cable to the same router is fine too. Away from home, connect the Mac to your phone's hotspot and scan the code again.

## Send from the iPhone's Share menu

Make this shortcut once. After that, open the Share menu in YouTube, Instagram or Spotify and pick it.

1. In the Shortcuts app, tap the plus and add the action **Get Contents of URL**.
2. In Encore on your Mac, open **From your phone**, click **Use the Share menu**, and copy the address. Paste it into the action. It ends with `video`. For sound only, end it with `audio`.
3. Open the action's options. Set Method to **POST**, add a **Text** field named `link`, and choose **Shortcut Input** as its value.
4. Tap the info button, turn on **Show in Share Sheet**, and name it Send to Encore.
5. The first time you use it, allow it to connect to your Mac.

Add **Show Notification** as a second action if you want to see Encore's answer.

### The address, for other tools

Send a POST request to the address with the link as plain text, as a form field called `link`, or as JSON:

```sh
curl --data 'https://youtu.be/...' 'http://192.168.1.20:51515/your-secret/video'
curl --json '{"link":"https://youtu.be/..."}' 'http://192.168.1.20:51515/your-secret/audio'
```

The answer is one line of text. The status is 200 when Encore took the link, 422 when it can't use it, and an empty 404 when the secret is wrong.

## If the page doesn't open

- Put both on the same Wi-Fi. Guest networks usually keep devices apart, and a VPN on the phone can too.
- If macOS asks whether Encore may accept incoming connections, choose Allow. You can change that later in System Settings, Network, Firewall, Options.
- If a browser on the phone asks to find devices on your local network, allow it.
- If it worked before, your router may have given your Mac a new number. Scan the code again, or tick **Use this Mac's name instead of its number** first, so it can't happen again. Some Android phones only understand the number.

## What keeps it private

- It's off until you turn it on, and Encore only listens while it's on.
- The address holds a random secret of 140 bits. Without it, everything gets an empty 404, and guessing gets slower with every try.
- **Make a new code** locks out every phone that used the old one.
- Encore only talks to devices with a private address, on IPv4, so nothing can reach it from the internet.
- Other websites can't use it through your phone's browser. Encore checks the name it's asked for, and takes links only from its own page or from a request that no web page can send.
- The page loads nothing from anywhere else. It sees the titles and progress of links sent from phones, and nothing else you download.
- Links are never written to a log.

The connection itself isn't encrypted, like most things that talk to each other at home. Someone who already controls your Wi-Fi could read the links you send, so leave it off on networks you don't trust.
