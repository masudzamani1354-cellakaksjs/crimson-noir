# Picture words of the course: id -> Commons candidates, tried in order. A plain title is a file chosen by hand;
# 'search:<query>' takes the first freely licensed bitmap Commons returns for that query. Whatever is picked is
# written to data/course/images.json with its licence, and every picture is looked at before it ships
# (a wrong or unclear one gets a hand-picked title here instead).
# Ids drawn as app illustrations (data/course/illustrations/*.png; licence recorded in images.json) are listed in
# ILLUSTRATED and never fetched: the Commons search gave unclear or wrong pictures for them (looked at 2026-12-29).
ILLUSTRATED = {'book', 'door', 'egg', 'pen', 'phone', 'rain', 'tea', 'tree', 'tv', 'umbrella', 'table', 'train', 'bicycle',
               'airplane', 'snow', 'hand', 'hospital', 'black_tea', 'school'}

IMAGES = {
    'cat': ['Cat November 2010-1a.jpg'],
    'dog': ['YellowLabradorLooking new.jpg', 'search:Labrador retriever portrait'],
    'bird': ['Passer domesticus male (15).jpg', 'search:house sparrow perched'],
    'fish': ['Goldfish3.jpg', 'search:goldfish'],
    'house': ['search:detached house Japan exterior'],
    'bread': ['Korb mit Brötchen.JPG', 'search:loaf of bread'],
    'coffee': ['A small cup of coffee.JPG', 'search:cup of coffee'],
    'tv': ['search:LCD television'],
    'bus': ['search:bus Japan'],
    'taxi': ['search:Tokyo taxi Toyota'],
    'school': ['search:school building'],
    'rain': ['search:rain'],
    'flower': ['search:rose flower'],
    'book': ['search:open book'],
    'pen': ['search:ballpoint pen'],
    'bag': ['search:backpack'],
    'car': ['search:Toyota Corolla sedan'],
    'umbrella': ['search:umbrella'],
    'phone': ['search:smartphone'],
    'station': ['search:railway platform Japan'],
    'money': ['search:yen coins'],
    'clock': ['search:clock'],
    'water': ['search:glass of water'],
    'rice': ['search:cooked rice'],
    'tea': ['search:green tea'],
    'door': ['search:door'],
    'window': ['search:window'],
    'table': ['search:wooden table'],
    'chair': ['search:chair'],
    'bed': ['search:bed bedroom interior hotel'],
    'tree': ['search:tree'],
    'apple': ['Red Apple.jpg', 'search:red apple'],
    'egg': ['search:eggs'],
    'milk': ['Milk glass.jpg', 'search:glass of milk'],
    'shop': ['search:convenience store Japan exterior'],
    'train': ['search:JR East E235 series Yamanote', 'search:commuter train Tokyo'],
    'bicycle': ['search:city bicycle'],
    'airplane': ['search:airliner'],
    'snow': ['search:snow winter'],
    'hand': ['search:open hand palm'],
    'hospital': ['search:hospital'],
    'street': ['search:Tehran street'],
}
