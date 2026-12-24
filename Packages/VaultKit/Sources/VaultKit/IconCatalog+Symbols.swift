// Apple's symbols a base, a view or a vault can have, in categories. Each category starts with "# " and its name; each symbol is
// on its line, a tab, then the words that find it besides its name.

extension IconCatalog {
    static let symbolTable = """
# Notes & Files
cylinder.split.1x2	database data storage
tray.full	inbox
tray.2	inbox trays
archivebox	archive storage box vault
folder	files
externaldrive	disk backup
internaldrive	disk storage
doc	page file
doc.text	document page file
doc.richtext	document article page
doc.plaintext	text document
doc.on.doc	copies duplicates
doc.text.image	document picture article
doc.text.magnifyingglass	research review
doc.badge.clock	drafts history versions
note.text	notes
list.bullet.rectangle	form list
list.bullet	list
list.number	steps ranking list
checklist	todo tasks
checkmark.circle	done tasks todo
checkmark.square	checkbox tasks todo
checkmark.seal	verified approved quality
list.clipboard	tasks
clipboard	copy paste
book	reading
book.closed	reading novel
books.vertical	library reading
bookmark	saved reading
text.book.closed	journal diary
character.book.closed	dictionary language words
magazine	press
newspaper	news articles press
scroll	history
text.quote	quotes citations
quote.bubble	quotes citations
text.alignleft	text paragraph
textformat	fonts typography letters
pencil	writing edit
pencil.line	writing
square.and.pencil	writing compose
pencil.tip	ink pen writing
pencil.and.scribble	sketch draft
applepencil.gen1	drawing ipad stylus
highlighter	study
scribble.variable	sketch draft
eraser	corrections
signature	contracts
paperclip	attachments
link	web url
pin	pinned important
tag	labels
number	numbers math
square.grid.2x2	grid cards dashboard
square.stack	stack collection
square.stack.3d.up	layers collection
rectangle.stack	cards deck collection
tablecells	table spreadsheet
menucard	menu restaurant leaflet
trash	deleted bin
# Work & Money
briefcase	work job business
case	work luggage
latch.2.case	documents legal
building.2	company office work
building	office company
building.columns	bank institutions
storefront	shop store business
signpost.right	directions choices
person.crop.rectangle	contacts id card
person.text.rectangle	id card badge profile
lanyardcard	badge conference event
chart.bar	stats statistics data
chart.bar.xaxis	stats report
chart.pie	budget stats
chart.line.uptrend.xyaxis	growth finance stocks
chart.dots.scatter	data statistics
chart.bar.doc.horizontal	report results
gauge.with.dots.needle.50percent	performance speed
dollarsign.circle	money finance
eurosign.circle	money finance
sterlingsign.circle	money finance pounds
yensign.circle	money finance
bitcoinsign.circle	crypto money
banknote	money cash
creditcard	payments money
wallet.bifold	money cards wallet
percent	discount taxes interest
plusminus	accounting math
scalemass	weight legal law
cart	shopping groceries
bag	shopping
basket	shopping groceries market
giftcard	gift voucher
calendar	dates agenda events
calendar.badge.clock	planning schedule deadlines
clock	time
alarm	wake reminders time
timer	time focus pomodoro
stopwatch	time sport
hourglass	time
bell	reminders notifications
megaphone	marketing announcements
target	goals focus
scope	goals aim focus
flag	goals milestones
flag.checkered	finish race goals
trophy	win awards
medal	win awards sport
rosette	award prize
key	passwords
key.horizontal	passwords access
lock	secret private
lock.shield	security private
shield	security protection insurance
checkmark.shield	security insurance
# People & Messages
person	contacts people
person.2	people team friends
person.3	group team
person.crop.circle	profile contact
person.crop.square	profile contact
figure.2	couple people
figure.2.and.child.holdinghands	family parents kids
figure.and.child.holdinghands	family parent child
figure.wave	hello people
figure.stand	person body
face.smiling	mood happy
eyes	look watch
eye	look watch vision
hand.raised	stop help
hand.thumbsup	like good
hand.wave	hello
hands.clap	applause bravo
hands.and.sparkles	clean magic
envelope	mail email
envelope.open	mail letters
paperplane	send messages newsletter
phone	calls
video	calls meetings
message	chat texts
bubble.left	chat comment
bubble.left.and.bubble.right	chat conversations messages
bubble.left.and.text.bubble.right	chat languages talk
exclamationmark.bubble	feedback alerts
questionmark.bubble	questions faq
at	email address username
heart	love
heart.circle	love favorites
hand.raised.fingers.spread	hello five
mustache	style dad
brain.head.profile	mind ideas psychology
person.and.background.dotted	portrait
# Ideas & Study
lightbulb	ideas
lightbulb.max	ideas bright
brain	mind knowledge
sparkles	magic new
wand.and.stars	magic
star	favorites
bolt	energy
flame	fire hot
graduationcap	school study education university
backpack	school
studentdesk	school class
ruler	measure
globe.desk	geography school
abacus	math count
function	math
sum	math total
x.squareroot	math
infinity	forever
compass.drawing	geometry design
atom	science physics
flask	science chemistry lab
testtube.2	science lab experiments
microbe	biology virus
fossil.shell	history nature
magnifyingglass	search research
questionmark.circle	questions help
exclamationmark.triangle	warnings problems
info.circle	information help
puzzlepiece	games
puzzlepiece.extension	plugins extensions
point.3.connected.trianglepath.dotted	network graph links
arrow.triangle.branch	branches versions git
arrow.triangle.2.circlepath	habits cycle routine
repeat	habits routine
text.bubble	speech remarks
translate	languages translation
character	letters language
peacesign	peace
# Home & Objects
house	home
house.lodge	cabin holidays
door.left.hand.closed	room door
door.garage.closed	garage
window.vertical.closed	window room
sofa	living room furniture
chair	furniture
chair.lounge	relax furniture
table.furniture	furniture dining
cabinet	furniture storage
bed.double	sleep hotels
lamp.desk	light desk
lamp.floor	light living room
fan	air cooling
washer	laundry
dishwasher	kitchen dishes
oven	kitchen cooking
refrigerator	kitchen food
frying.pan	cooking kitchen recipes
shower	bathroom
bathtub	bathroom relax
sink	bathroom kitchen
toilet	bathroom
fireplace	warm winter home
lightswitch.on	electricity home
powerplug	electricity
hammer	building tools diy
wrench.adjustable	tools repairs
screwdriver	tools repairs
wrench.and.screwdriver	tools repairs
paintbrush	art painting design
paintbrush.pointed	art drawing
scissors	cut craft sewing
bandage	craft first aid
gift	presents
shippingbox	packages delivery orders
truck.box	delivery moving
cube	3d products
umbrella	rain insurance
eyeglasses	vision reading
sunglasses	summer style
tshirt	clothes wardrobe
shoe	clothes shoes
hanger	clothes wardrobe laundry
handbag	fashion shopping
crown	best
comb	hair beauty
balloon	party birthday
balloon.2	party birthday
party.popper	party celebration events
fireworks	party celebration new year
stroller	baby kids
teddybear	baby toys kids
pawprint	pets animals
# Travel & Places
airplane	travel trips flights
airplane.departure	travel trips flights
car	driving
car.2	traffic carpool
bolt.car	electric car
bus	transport
tram	transport train
train.side.front.car	transport train
cablecar	transport mountain
ferry	boat transport
sailboat	boat sea
bicycle	bike sport
scooter	transport city
motorcycle	transport road trip
fuelpump	gas car
ev.charger	electric car
parkingsign.circle	parking car
road.lanes	road trip highway
suitcase	travel trips
suitcase.rolling	travel trips luggage
map	places travel
mappin.and.ellipse	places location
mappin	places location
location	places gps
safari	browser compass
globe	world web languages
globe.americas	world america earth
globe.europe.africa	world europe africa earth
globe.asia.australia	world asia earth
tent	camping outdoors
tent.2	camping outdoors
binoculars	exploration birds
beach.umbrella	beach summer holidays
ticket	events
building.2.crop.circle	city
figure.walk	walks steps
stairs	floors home
# Nature & Weather
leaf	nature plants garden
tree	nature garden
camera.macro	flower nature garden
laurel.leading	nature award
mountain.2	hiking outdoors nature
water.waves	sea ocean swim
drop	water
sun.max	weather summer
sunrise	morning
sunset	evening
sun.horizon	morning evening
moon	night sleep
moon.stars	night sleep
moon.zzz	sleep rest
sparkle	star shine
cloud	weather
cloud.sun	weather
cloud.rain	weather
cloud.bolt	weather storm
cloud.snow	weather winter
snowflake	winter cold
wind	weather air
tornado	storm
rainbow	weather color
thermometer.medium	temperature weather
humidity	weather water
dog	pets animals
cat	pets animals
bird	animals nature
fish	animals sea fishing
hare	animals fast
tortoise	animals slow
lizard	animals
ladybug	insects bugs
ant	insects bugs
# Food & Health
fork.knife	food recipes restaurants cooking
fork.knife.circle	food restaurants
cup.and.saucer	coffee tea
mug	coffee tea drinks
takeoutbag.and.cup.and.straw	fast food lunch
wineglass	wine drinks
waterbottle	water sport drinks
carrot	food vegetables recipes
birthday.cake	birthdays party
popcorn	movies cinema
heart.text.square	health medical
heart.text.clipboard	health medical checkup
waveform.path.ecg	health heart pulse
cross.case	medical health
cross	medical health
stethoscope	doctor medical health
pills	medicine health
pill	medicine health
syringe	vaccine medical health
medical.thermometer	fever health
ear	hearing listen
mouth	dentist speech
lungs	breathing health
bed.double.circle	sleep health
zzz	sleep rest
dumbbell	workout gym fitness sport
figure.run	running sport fitness
figure.yoga	yoga sport fitness
figure.mind.and.body	meditation wellness
figure.strengthtraining.traditional	gym workout sport
figure.pool.swim	swimming sport
figure.outdoor.cycle	cycling bike sport
figure.hiking	hiking outdoors sport
figure.climbing	climbing sport
figure.skiing.downhill	ski winter sport
figure.surfing	surf sea sport
figure.dance	dance party
figure.boxing	boxing sport
figure.martial.arts	martial arts sport
# Arts & Leisure
music.note	music songs
music.note.list	music playlists
music.quarternote.3	music songs
headphones	music podcasts audio
mic	podcasts voice audio
music.mic	singing karaoke
guitars	music instruments
pianokeys	music piano instruments
metronome	music practice
radio	music audio
hifispeaker	music audio
opticaldisc	cd vinyl albums
recordingtape	audio tapes voicemail
waveform	sound audio
film	movies cinema
film.stack	movies collection
movieclapper	movies filming cinema
play.rectangle	videos youtube
tv	series shows
theatermasks	theater
gamecontroller	games gaming
arcade.stick.console	games retro
dice	games luck
die.face.5	games luck
suit.spade	cards poker games
suit.heart	cards games love
suit.club	cards games
suit.diamond	cards games
checkerboard.rectangle	chess games
camera	photography photos
camera.aperture	photography lens
photo	images pictures
photo.on.rectangle	images gallery
photo.artframe	art museum gallery
paintpalette	art colors design
pencil.and.ruler	design drawing
swatchpalette	colors design
eyedropper	colors design
lasso	design selection
soccerball	football sport
basketball	sport
tennis.racket	sport
tennisball	sport
volleyball	sport
baseball	sport
american.football	sport
football	sport
rugbyball	sport rugby
cricket.ball	sport
hockey.puck	sport ice
figure.golf	golf sport
skateboard	sport
surfboard	sport sea
snowboard	sport winter
skis	sport winter
oar.2.crossed	rowing kayak sport
sportscourt	sport stadium
# Tech & Code
laptopcomputer	computer mac
desktopcomputer	computer mac
display	screen monitor
macbook.and.iphone	devices apple
iphone	phone apps
ipad	tablet
applewatch	watch
airpods	music headphones
visionpro	headset vr
keyboard	typing
computermouse	computer
printer	paper
scanner	paper
server.rack	servers hosting
cpu	processor chip hardware
memorychip	hardware ram
sdcard	storage photos
opticaldiscdrive	storage hardware
simcard	phone
wifi	internet network
antenna.radiowaves.left.and.right	network radio signal
dot.radiowaves.left.and.right	signal broadcast
network	internet web
personalhotspot	network links
icloud	cloud sync
terminal	code commands
chevron.left.forwardslash.chevron.right	code programming development
curlybraces	code json programming
command	shortcuts keyboard
gearshape	settings
gearshape.2	settings automation
slider.horizontal.3	settings filters
switch.2	settings toggles
app	application
app.badge	application notifications
apps.iphone	application phone
macwindow	application window
qrcode	scan code
barcode	scan products
robotic.vacuum	robot home
bolt.horizontal	automation fast
# Shapes
circle	round
circle.dashed	round draft
circle.lefthalf.filled	contrast half
circle.grid.3x3	dots grid
circle.hexagongrid	pattern colors
square	shape
squareshape	shape
triangle	shape
diamond	shape
hexagon	shape
pentagon	shape
octagon	shape stop
seal	badge shape
rhombus	shape
capsule	shape
oval	shape
staroflife	medical shape
asterisk	shape note
plus.circle	add
xmark.circle	close wrong
arrow.up.right	link growth
arrow.right.circle	next
arrow.clockwise	refresh repeat
location.north	arrow direction
cube.transparent	3d shape
pyramid	3d shape
cone	3d shape
cylinder	3d shape database
view.3d	3d
"""
}
