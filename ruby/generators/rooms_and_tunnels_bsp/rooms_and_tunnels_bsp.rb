class RoomsAndTunnelsBsp
  PUTS_DELAY_LONG = 1
  PUTS_DELAY = 0.2

  PARTITION_MIN_HEIGHT = 5
  PARTITION_MIN_WIDTH  = 7

  CAVE_HEIGHT    = 40
  CAVE_WIDTH     = 80

  DOORS          = ["+", "'"]
  WALL           = "#"
  CORRIDOR_FLOOR = ","
  FLOOR          = "."
  ROCK           = " "
  STAIRS_UP      = "▟"

  ROCK_OR_WALL      = ["#", " "]
  FLOOR_OR_CORRIDOR = [".", ","]

  DEBUG_HORIZ    = "-"
  DEBUG_VERT     = "|"

  TREASURES = %w{ ä $ ♦ ♥ € }
  ENTITIES = ('A'..'z').to_a + TREASURES

  attr_reader :cave_height, :cave_width, :debug, :solo_level, :map, :container

  # probably can just use a vanilla struct instead of a class
  class Container
    ATTRIBUTES = [:top_left_col, :top_left_row, :bottom_right_col, :bottom_right_row, :children]
    attr_accessor *ATTRIBUTES

    def initialize **args
      ATTRIBUTES.each { |attr| send("#{attr}=", args[attr]) }
    end

    def split child_one, child_two
      [
        self.class.new(**ATTRIBUTES.inject({}) do |hash, attr|
        hash[attr] = child_one[attr] || send("#{attr}")
        hash
        end),
        self.class.new(**ATTRIBUTES.inject({}) do |hash, attr|
          hash[attr] = child_two[attr] || send("#{attr}")
          hash
        end)
      ]
    end

    def random_room_coords!
      @random_room_coords = nil
      @outer_border_coords = nil

      random_room_coords
    end

    def random_room_coords
      return @random_room_coords unless @random_room_coords.nil?

      (height, width) = random_height_and_width

      @random_room_coords = [
        [
          tlcr = rand((top_left_row + 1)..(bottom_right_row - height)),
          tlcc = rand((top_left_col + 1)..(bottom_right_col - width))
        ],
        [
          tlcr + height,
          tlcc + width
        ]
      ]
    end

    def outer_border_coords
      return @outer_border_coords unless @outer_border_coords.nil?
      return unless @random_room_coords

      # top left corner, bottom right corner
      ((tlr, tlc), (brr, brc)) = @random_room_coords

      ((tlr + 1)..(brr - 1)).map {|row| [row, tlc]} +
        ((tlr + 1)..(brr - 1)).map {|row| [row, brc]} +
        ((tlc + 1)..(brc - 1)).map {|col| [tlr, col]} +
        ((tlc + 1)..(brc - 1)).map {|col| [brr, col] }
    end

    def random_room_floor_space
      return unless @random_room_coords

      ((tlr, tlc), (brr, brc)) = @random_room_coords

      puts "containre random floor space"
      puts "#{tlr}..#{brr} #{tlc}..#{brc}"

      [rand(tlr..brr), rand(tlc..brc)]
    end

    def spaces
      return 0 unless @random_room_coords

      ((tlr, tlc), (brr, brc)) = @random_room_coords

      (brc - tlc - 2) * (brr - tlr - 2)
    end

    private

    def random_height_and_width
      [
        rand(PARTITION_MIN_HEIGHT..(top_left_row - bottom_right_row).abs) - 2,
        rand(PARTITION_MIN_WIDTH..(top_left_col - bottom_right_col).abs) - 2,
      ]
    end
  end

  def initialize(cave_height: CAVE_HEIGHT, cave_width: CAVE_WIDTH, debug: false, solo_level: nil)
    @cave_height = cave_height
    @cave_width = cave_width
    @debug = debug
    @solo_level = solo_level
  end

  def self.generate(**args)
    new(**args).generate
  end

  def generate
    @map = Array.new(cave_height) { Array.new(cave_width, ROCK) }

    # generation and stuff
    container = Container.new top_left_row: 0,
                              top_left_col: 0,
                              bottom_right_row: cave_height - 1,
                              bottom_right_col: cave_width - 1
    # partition container
    partition(container, 0)

    # initial puts map debugging
    puts_map_debugging_container container
    tunnel_midpoints container
    place_rooms container
    annex_adjacent_corridors
    wallify
    place_doors
    place_stairs
    corridors_to_floors
    place_entities container

    puts_map_debugging
  end

  private

  def partition(container, current_depth)
    # Ruby's rand is nil when the range goes from hight to low
    # Should that implementation change, this will break
    (mid_row, mid_col) = [
      rand((container.top_left_row + PARTITION_MIN_HEIGHT)..(
        container.bottom_right_row - PARTITION_MIN_HEIGHT)),
      rand((container.top_left_col + PARTITION_MIN_WIDTH)..(
        container.bottom_right_col - PARTITION_MIN_WIDTH))
    ]

    child_containers =
      if rand(1..5) < current_depth and current_depth > 0
        nil
      elsif mid_row and (mid_col.nil? || rand(2) == 1)
        # horizontal split
        container.split({bottom_right_row: mid_row}, {top_left_row: mid_row})
      elsif mid_col
        # vertical split
        container.split({bottom_right_col: mid_col}, {top_left_col: mid_col})
      else
        # cannot split
        nil
      end

    return container if child_containers.nil?

    container.children = child_containers.map do |child_container|
      partition(child_container, current_depth + 1)
    end

    container
  end

  def tunnel_midpoints container
    return unless container.children

    (child1, child2) = container.children

    mr1 = midpoint(child1.top_left_row, child1.bottom_right_row)
    mc1 = midpoint(child1.top_left_col, child1.bottom_right_col)

    mr2 = midpoint(child2.top_left_row, child2.bottom_right_row)
    mc2 = midpoint(child2.top_left_col, child2.bottom_right_col)

    (mr1..mr2).each do |row|
      (mc1..mc2).each do |col|
        map[row][col] = CORRIDOR_FLOOR
      end
    end

    puts_map_debugging delay: PUTS_DELAY, message: "Tunneling midpoints"

    tunnel_midpoints(child1)
    tunnel_midpoints(child2)
  end

  def midpoint low, high
    ((high - low) / 2 + low).round
  end

  def place_rooms container
    if container.children
      container.children.map {|child| place_rooms(child)}
    else
      return if rand(10) == 0

      ((tlr, tlc), (brr, brc)) = container.random_room_coords

      # Add flooring
      Range.new(tlr + 1, brr - 1).each do |row|
        Range.new(tlc + 1, brc - 1).each do |col|
          map[row][col] = FLOOR
        end
      end

      # extend corridor to room if needed
      puts_map_debugging_adjacent container.outer_border_coords
      if container.outer_border_coords.none? {|coords| adjacent_corridor? *coords }
        corridor_coord = [
          midpoint(container.top_left_row, container.bottom_right_row),
          midpoint(container.top_left_col, container.bottom_right_col)
        ]
        extend_corridor corridor_coord, [tlr, tlc, brr, brc]
      end

      puts_map_debugging message: "Placing rooms"
    end
  end

  def adjacent_corridor? row, col
    row >= 0 and col >= 0 and
      row < cave_height and col < cave_width and
      map.dig(row, col) == CORRIDOR_FLOOR
  end

  def extend_corridor corridor_coords, corner_coords
    (corridor_row, corridor_col) = corridor_coords
    (tlr, tlc, brr, brc) = corner_coords

    if corridor_row < tlr + 1 || corridor_row > brr - 1
      corridor_row = one_step_towards corridor_row, tlr + 1
    elsif corridor_col < tlc + 1 || corridor_col > brc - 1
      corridor_col = one_step_towards corridor_col, tlc + 1
    else
      return
    end

    map[corridor_row][corridor_col] = CORRIDOR_FLOOR
    puts_map_debugging delay: 0.3, message: "Extending corridor to room"
    extend_corridor [corridor_row, corridor_col], corner_coords
  end

  def one_step_towards start, destination
    start + ((destination - start) / (destination - start).abs).floor
  end

  def annex_adjacent_corridors
    cave_height.times do |row|
      cave_width.times do |col|
        map[row][col] = FLOOR if should_be_annexed?(row, col)
      end
    end
  end

  def should_be_annexed? row, col
    return false if map[row][col] != CORRIDOR_FLOOR ||
      row <= 0 || col <= 0 || row+1 >= cave_height || col+1 >= cave_width

    not(
      (map[row][col+1] == ROCK and map[row][col-1] == ROCK) or
      (map[row+1][col] == ROCK and map[row-1][col] == ROCK)
    ) and
      neighboring_floor?(row, col)
  end

  def neighboring_floor? row, col
    map.dig(row + 1, col) == FLOOR ||
      (row > 0 && map.dig(row - 1, col) == FLOOR) ||
      map.dig(row, col + 1) == FLOOR ||
      (col > 0 && map.dig(row, col - 1) == FLOOR)
  end

  def diagonal_to_floor? row, col
    map.dig(row + 1, col + 1) == FLOOR ||
      (col > 0 && map.dig(row + 1, col - 1) == FLOOR) ||
      (row > 0 && map.dig(row - 1, col + 1) == FLOOR) ||
      (row > 0 && col > 0 && map.dig(row - 1, col - 1) == FLOOR)
  end

  def wallify
    cave_height.times do |row|
      cave_width.times do |col|
        next unless map[row][col] == ROCK && (neighboring_floor?(row, col) || diagonal_to_floor?(row, col))
        map[row][col] = WALL
      end
    end
  end

  def place_doors
    cave_height.times do |row|
      cave_width.times do |col|
        map[row][col] = DOORS.sample if should_be_door(row, col)
      end
    end
  end

  def should_be_door row, col
    FLOOR_OR_CORRIDOR.member?(map[row][col]) and
    (
      (map[row][col+1] == WALL and map[row][col-1] == WALL) or
        (map[row+1][col] == WALL and map[row-1][col] == WALL)
    ) and
      neighboring_floor?(row, col)
  end

  def place_stairs
    return unless solo_level

    row = rand(0..(cave_height-1))
    col = rand(0..(cave_width-1))

    if map[row][col] == FLOOR and neighboring_floor?(row, col)
      map[row][col] = STAIRS_UP
    else
      place_stairs
    end
  end

  def corridors_to_floors
    cave_height.times do |row|
      cave_width.times do |col|
        map[row][col] = FLOOR if map[row][col] == CORRIDOR_FLOOR
      end
    end
  end

  def place_entities container
    return unless solo_level

    if container.children
      container.children.each {|child| place_entities(child)}
    else
      chance = rand 100

      # 20% chance empty room
      if chance == 0
        # treasure room
      elsif chance < 80
        # has entities
        spaces = container.spaces

        max_entities = [solo_level, (spaces * 0.75).round].min
        min_entities = [(solo_level / 3).round + 1, max_entities].min
        entities = rand(min_entities..max_entities).times.map { ENTITIES.sample }

        entities.each do |entity|
          (row, col) = container.random_room_floor_space

          # the entity is thrown out if not a floor; this
          # guarantees the loop will end rather than continue
          # forever if there are no floors left
          map[row][col] = entity if map[row][col] == FLOOR
        end
      end
    end
  end

  def puts_map_debugging_container container
    map_with_dividers = Marshal.load(Marshal.dump(map))

    # switch back to map_with_dividers
    puts_map_debugging_container_boundaries container, map_with_dividers
    puts_map_debugging render_map: map_with_dividers
    puts "Container boundaries"

    sleep PUTS_DELAY_LONG
  end

  def puts_map_debugging_container_boundaries container, map_with_dividers
    vert_div_coords = (container.top_left_row..container.bottom_right_row).map {|r| [r, container.bottom_right_col] }
    horiz_div_coords = (container.top_left_col..container.bottom_right_col).map {|c| [container.bottom_right_row, c]}

    vert_div_coords.each { | (row, col) | map_with_dividers[row][col] = DEBUG_VERT }
    horiz_div_coords.each { | (row, col) | map_with_dividers[row][col] = DEBUG_HORIZ }

    if container.children
      container.children.each do |child|
        puts_map_debugging_container_boundaries child, map_with_dividers
      end
    end
  end

  def puts_map_debugging render_map: map, delay: PUTS_DELAY, message: nil
    return unless debug

    puts "`" * (cave_width + 2)
    cave_height.times do |row|
      print "`"
      cave_width.times do |col|
        print render_map[row][col] || "-"
      end
      print "`\n"
    end
    puts "`" * (cave_width + 2)
    puts message if message

    sleep delay
  end

  def puts_map_debugging_adjacent coords
    tmp_map = Marshal.load(Marshal.dump(map))

    coords.each do |(row, col)|
      next unless row >= 0 and col >= 0 and row < cave_height and col < cave_width

      tmp_map[row][col] = map[row][col] == CORRIDOR_FLOOR ? '!' : '?'
    end

    puts_map_debugging render_map: tmp_map, message: "Checking adjacent corridors"

    sleep PUTS_DELAY
  end
end
