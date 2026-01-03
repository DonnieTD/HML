{-|
HML — A Structural Core for Machine Learning
===========================================

This file presents a *complete XOR neural network* built from
first principles, using only:

  • monoidal folds
  • structural induction
  • explicit forward evaluation

There is:
  • no training
  • no backprop
  • no optimizers

Forward evaluation is treated as a **first-class semantic pass**,
not as an incidental lambda hidden in `main`.

-----------------------------------------------------------------------
CORE IDEA
-----------------------------------------------------------------------

We separate:

  • Structure   — what the network *is*
  • Semantics   — how the structure is *interpreted*
  • Execution   — when we *run* the semantics

This file defines:
  • neuron  (structure)
  • layer   (structure)
  • forward (semantics)

Later, backward semantics will be added *without changing structure*.
-----------------------------------------------------------------------
-}

module Main (main) where
--
import Data.Monoid (Sum(..))

import qualified Data.ByteString as BS

import qualified Data.ByteString.Char8 as BSC

import System.Directory (doesFileExist, renameFile)

import System.Directory (doesDirectoryExist, createDirectoryIfMissing)

import Crypto.Hash (hashlazy, Digest, SHA256(..))

import qualified Data.ByteString.Lazy as BL

import Data.ByteArray.Encoding (convertToBase, Base(Base16))

--------------------------------------------------------------------------------
-- STRUCTURE: NEURON
--------------------------------------------------------------------------------

{-|
A neuron is:

  • many inputs
  • combined with a Monoid
  • followed by an activation function

This is a *structural definition*, not execution.
-}
neuron
  :: Monoid m
  => [m]
  -> (m -> o)
  -> o
neuron inputs activation =
  activation (mconcat inputs)

--------------------------------------------------------------------------------
-- STRUCTURE: LAYER
--------------------------------------------------------------------------------

{-|
A layer is an induction over neurons.

It:
  • applies everywhere
  • never fails
  • never short-circuits
-}
layer
  :: Monoid m
  => [[m]]
  -> (m -> o)
  -> [o]
layer inputs activation =
  map (\ins -> neuron ins activation) inputs

--------------------------------------------------------------------------------
-- ACTIVATIONS (MORPHISMS)
--------------------------------------------------------------------------------

sigmoid :: Floating a => a -> a
sigmoid x = 1 / (1 + exp (-x))

step :: (Ord a, Num a) => a -> a
step x = if x > 0 then 1 else 0

--------------------------------------------------------------------------------
-- WEIGHTED INPUTS (MONOID EMBEDDING)
--------------------------------------------------------------------------------

{-|
Weights are embedded into the Monoid itself.

This keeps the neuron definition unchanged.
-}
weighted :: Double -> Double -> Sum Double
weighted w x = Sum (w * x)

--------------------------------------------------------------------------------
-- NETWORK STRUCTURE (XOR)
--------------------------------------------------------------------------------

{-|
Hidden layer structure.

Two neurons:
  • one approximates OR
  • one approximates AND
-}
hiddenLayer :: [Double] -> [Double]
hiddenLayer [x1, x2] =
  layer
    [ [ weighted  1 x1, weighted  1 x2, Sum (-0.5) ]  -- OR-like
    , [ weighted  1 x1, weighted  1 x2, Sum (-1.5) ]  -- AND-like
    ]
    (sigmoid . getSum)

hiddenLayer _ =
  error "hiddenLayer expects exactly 2 inputs"

{-|
Output layer structure.

Combines OR and AND to form XOR.
-}
outputLayer :: [Double] -> Double
outputLayer [h1, h2] =
  neuron
    [ weighted  1 h1
    , weighted (-2) h2
    , Sum (-0.5)
    ]
    (step . getSum)

outputLayer _ =
  error "outputLayer expects exactly 2 inputs"

--------------------------------------------------------------------------------
-- FORWARD SEMANTICS
--------------------------------------------------------------------------------

{-|
Forward evaluation of the XOR network.

This is a *semantic interpretation* of the structure.
No structure is defined here — only traversal and evaluation.
-}
forward :: [Double] -> Double
forward inputs =
  let hidden = hiddenLayer inputs
  in outputLayer hidden

--------------------------------------------------------------------------------
-- DEMO DATA
--------------------------------------------------------------------------------

xorInputs :: [[Double]]
xorInputs =
  [ [0, 0]
  , [0, 1]
  , [1, 0]
  , [1, 1]
  ]

--------------------------------------------------------------------------------
-- DERIVATIVES (LOCAL MORPHISMS)
--------------------------------------------------------------------------------

sigmoid' :: Double -> Double
sigmoid' y =
  -- derivative of sigmoid, expressed in terms of output y
  y * (1 - y)

step' :: Double -> Double
step' _ =
  -- step function derivative is zero almost everywhere
  0
--

--------------------------------------------------------------------------------
-- BACKWARD SEMANTICS
--------------------------------------------------------------------------------

{-|
Backward evaluation of the XOR network.

Computes:
  ∂output / ∂inputs

This is a semantic pass over the same structure
used by `forward`.

No structure is defined here.
-}
backward :: [Double] -> [Double]
backward inputs@[x1, x2] =
  let
    ------------------------------------------------------------------
    -- Forward pass (reuse values)
    ------------------------------------------------------------------
    h@[h1, h2] = hiddenLayer inputs
    out        = outputLayer h

    ------------------------------------------------------------------
    -- Output layer gradients
    ------------------------------------------------------------------
    -- output = step(z)
    -- step' = 0, but we keep the structure explicit
    dOut_dZout = step' out

    -- z = 1*h1 + (-2)*h2 - 0.5
    dZout_dh1 =  1
    dZout_dh2 = -2

    dOut_dh1 = dOut_dZout * dZout_dh1
    dOut_dh2 = dOut_dZout * dZout_dh2

    ------------------------------------------------------------------
    -- Hidden layer gradients
    ------------------------------------------------------------------
    -- h1 = sigmoid(z1)
    -- z1 = x1 + x2 - 0.5
    dz1_dx1 = 1
    dz1_dx2 = 1

    dh1_dz1 = sigmoid' h1

    dOut_dx1_via_h1 = dOut_dh1 * dh1_dz1 * dz1_dx1
    dOut_dx2_via_h1 = dOut_dh1 * dh1_dz1 * dz1_dx2

    -- h2 = sigmoid(z2)
    -- z2 = x1 + x2 - 1.5
    dz2_dx1 = 1
    dz2_dx2 = 1

    dh2_dz2 = sigmoid' h2

    dOut_dx1_via_h2 = dOut_dh2 * dh2_dz2 * dz2_dx1
    dOut_dx2_via_h2 = dOut_dh2 * dh2_dz2 * dz2_dx2

    ------------------------------------------------------------------
    -- Combine contributions (monoidal intuition)
    ------------------------------------------------------------------
    dOut_dx1 = dOut_dx1_via_h1 + dOut_dx1_via_h2
    dOut_dx2 = dOut_dx2_via_h1 + dOut_dx2_via_h2

  in
    [ dOut_dx1, dOut_dx2 ]

backward _ =
  error "backward expects exactly 2 inputs"

--------------------------------------------------------------------------------
-- WEIGHTS (PURE DATA)
--------------------------------------------------------------------------------

data Weights = Weights
  { w1  :: Double
  , w2  :: Double
  , b1  :: Double
  , w3  :: Double
  , w4  :: Double
  , b2  :: Double
  , wo1 :: Double
  , wo2 :: Double
  , bo  :: Double
  }
  deriving (Show, Read)


--------------------------------------------------------------------------------
-- WEIGHT ARTIFACT HANDLING
--------------------------------------------------------------------------------

weightsFile :: FilePath
weightsFile = "weights.txt"

initialWeights :: Weights
initialWeights =
  Weights 0.1 0.1 0.1
          0.1 0.1 0.1
          0.1 0.1 0.1

loadOrInitWeights :: IO Weights
loadOrInitWeights = do
  exists <- doesFileExist weightsFile
  if exists
    then do
      putStrLn "Loading existing weights artifact..."
      w <- loadWeights weightsFile   -- STRICT
      w `seq` pure w                 -- extra safety, documents intent
    else do
      putStrLn "No weights artifact found. Initializing weights..."
      pure initialWeights

--------------------------------------------------------------------------------
-- FORWARD SEMANTICS (PARAMETERIZED)
--------------------------------------------------------------------------------

forwardW :: Weights -> [Double] -> Double
forwardW w [x1, x2] =
  let
    h1 = sigmoid (w1 w * x1 + w2 w * x2 + b1 w)
    h2 = sigmoid (w3 w * x1 + w4 w * x2 + b2 w)
  in
    sigmoid (wo1 w * h1 + wo2 w * h2 + bo w)

forwardW _ _ =
  error "forwardW expects exactly 2 inputs"
--------------------------------------------------------------------------------
-- LOSS
--------------------------------------------------------------------------------

mse :: Double -> Double -> Double
mse y yHat =
  (y - yHat) ^ 2

--------------------------------------------------------------------------------
-- TRAINING
--------------------------------------------------------------------------------

learningRate :: Double
learningRate = 0.5

trainStep :: Weights -> ([Double], Double) -> Weights
trainStep w ([x1, x2], y) =
  let
    -- Forward
    h1 = sigmoid (w1 w * x1 + w2 w * x2 + b1 w)
    h2 = sigmoid (w3 w * x1 + w4 w * x2 + b2 w)
    o  = sigmoid (wo1 w * h1 + wo2 w * h2 + bo w)

    -- Gradients
    dL_do = 2 * (o - y)
    do_dz = o * (1 - o)

    dL_dz = dL_do * do_dz

    -- Output weights
    dwo1 = dL_dz * h1
    dwo2 = dL_dz * h2
    dbo  = dL_dz

    -- Hidden layer
    dh1 = dL_dz * wo1 w
    dh2 = dL_dz * wo2 w

    dh1_dz1 = h1 * (1 - h1)
    dh2_dz2 = h2 * (1 - h2)

  in
    w
      { wo1 = wo1 w - learningRate * dwo1
      , wo2 = wo2 w - learningRate * dwo2
      , bo  = bo  w - learningRate * dbo
      , w1  = w1  w - learningRate * dh1 * dh1_dz1 * x1
      , w2  = w2  w - learningRate * dh1 * dh1_dz1 * x2
      , b1  = b1  w - learningRate * dh1 * dh1_dz1
      , w3  = w3  w - learningRate * dh2 * dh2_dz2 * x1
      , w4  = w4  w - learningRate * dh2 * dh2_dz2 * x2
      , b2  = b2  w - learningRate * dh2 * dh2_dz2
      }


train :: Int -> Weights -> [([Double], Double)] -> Weights
train 0 w _ = w
train n w samples =
  train (n - 1) (foldl trainStep w samples) samples


saveWeights :: FilePath -> Weights -> IO ()
saveWeights path w = do
  let tmp = path ++ ".tmp"
  writeFile tmp (show w)
  renameFile tmp path


loadWeights :: FilePath -> IO Weights
loadWeights path = do
  contents <- BS.readFile path
  pure (read (BSC.unpack contents))
--
--------------------------------------------------------------------------------
-- INPUT FILE
--------------------------------------------------------------------------------

loadSamples :: FilePath -> IO [([Double], Double)]
loadSamples path = do
  contents <- BS.readFile path   -- STRICT
  let text = BSC.unpack contents
  pure
    [ ([x1, x2], y)
    | line <- lines text
    , let ws = words line
    , length ws == 3
    , let [x1, x2, y] = map read ws
    ]

--------------------------------------------------------------------------------
-- XOR PERMUTATION ENGINE (STEP 1)
--------------------------------------------------------------------------------

type Sample = ([Double], Double)

permuteSampleA :: Sample -> Sample
permuteSampleA ([x1, x2], y) =
  ([1 - x1, x2], y)

permuteSampleB :: Sample -> Sample
permuteSampleB ([x1, x2], y) =
  ([x1, 1 - x2], y)

loadInputs :: FilePath -> IO [Sample]
loadInputs path = loadSamples path

saveInputs :: FilePath -> [Sample] -> IO ()
saveInputs path samples = do
  let tmp = path ++ ".tmp"
      linesOut =
        [ unwords (map show [x1, x2, y])
        | ([x1, x2], y) <- samples
        ]
  writeFile tmp (unlines linesOut)
  renameFile tmp path

inputsFile :: FilePath
inputsFile = "inputs.txt"

permFlagFile :: FilePath
permFlagFile = "inputs.perm.flag"

runPermutationEngine :: IO ()
runPermutationEngine = do
  ------------------------------------------------------------------
  -- Read permutation flag (A / B)
  ------------------------------------------------------------------
  flagExists <- doesFileExist permFlagFile

  flag <-
    if flagExists
      then do
        bs <- BS.readFile permFlagFile
        pure (BSC.unpack bs)
      else pure "A"

  ------------------------------------------------------------------
  -- Load latest runtime inputs
  ------------------------------------------------------------------
  samples <- loadInputs inputsFile

  ------------------------------------------------------------------
  -- Apply permutation
  ------------------------------------------------------------------
  let (newFlag, permuted) =
        case take 1 flag of
          "A" -> ("B", map permuteSampleA samples)
          _   -> ("A", map permuteSampleB samples)

  ------------------------------------------------------------------
  -- Commit permuted inputs as an artifact
  ------------------------------------------------------------------
  _ <- commitInputs permuted ("Permutation " ++ newFlag)

  ------------------------------------------------------------------
  -- Update runtime inputs.txt atomically
  ------------------------------------------------------------------
  saveInputs inputsFile permuted

  ------------------------------------------------------------------
  -- Update permutation flag atomically
  ------------------------------------------------------------------
  let tmpFlag = permFlagFile ++ ".tmp"
  writeFile tmpFlag newFlag
  renameFile tmpFlag permFlagFile

  ------------------------------------------------------------------
  -- Done
  ------------------------------------------------------------------
  putStrLn ("PermutationEngine: applied variant " ++ newFlag)

--------------------------------------------------------------------------------
-- VERSIONING (PURE)
--------------------------------------------------------------------------------

data Version = Version
  { vMajor :: Int
  , vMinor :: Int
  , vPatch :: Int
  }
  deriving (Eq, Show, Read)

initialVersion :: Version
initialVersion = Version 0 0 0

nextVersion :: Version -> Version
nextVersion (Version a b c) =
  Version a b (c + 1)

versionToString :: Version -> String
versionToString (Version a b c) =
  show a ++ "-" ++ show b ++ "-" ++ show c

--------------------------------------------------------------------------------
-- WEIGHTS METADATA
--------------------------------------------------------------------------------

data WeightsMeta = WeightsMeta
  { metaRunName :: FilePath
  , metaAccuracy :: Double
  }
  deriving (Show, Read)

--------------------------------------------------------------------------------
-- WEIGHTS PATHS
--------------------------------------------------------------------------------

weightsDir :: FilePath
weightsDir = "weights"

weightsMetaFile :: FilePath
weightsMetaFile = weightsDir ++ "/weights-meta.json"

--------------------------------------------------------------------------------
-- INPUTS METADATA
--------------------------------------------------------------------------------

data InputsMeta = InputsMeta
  { metaInputsName :: FilePath
  , metaInputsHash :: String
  , metaNote       :: String
  }
  deriving (Show, Read)

--------------------------------------------------------------------------------
-- INPUTS PATHS
--------------------------------------------------------------------------------

inputsDir :: FilePath
inputsDir = "inputs"

inputsMetaFile :: FilePath
inputsMetaFile = inputsDir ++ "/inputs-meta.json"


--------------------------------------------------------------------------------
-- METADATA IO (STRICT)
--------------------------------------------------------------------------------

loadWeightsMeta :: IO [WeightsMeta]
loadWeightsMeta = do
  exists <- doesFileExist weightsMetaFile
  if exists
    then do
      bs <- BS.readFile weightsMetaFile
      let meta = read (BSC.unpack bs)
      meta `seq` pure meta
    else pure []

saveWeightsMeta :: [WeightsMeta] -> IO ()
saveWeightsMeta metas = do
  let tmp = weightsMetaFile ++ ".tmp"
  writeFile tmp (show metas)
  renameFile tmp weightsMetaFile

--------------------------------------------------------------------------------
-- INPUTS METADATA IO
--------------------------------------------------------------------------------

loadInputsMeta :: IO [InputsMeta]
loadInputsMeta = do
  exists <- doesFileExist inputsMetaFile
  if exists
    then do
      bs <- BS.readFile inputsMetaFile
      let meta = read (BSC.unpack bs)
      meta `seq` pure meta
    else pure []

saveInputsMeta :: [InputsMeta] -> IO ()
saveInputsMeta metas = do
  let tmp = inputsMetaFile ++ ".tmp"
  writeFile tmp (show metas)
  renameFile tmp inputsMetaFile

--------------------------------------------------------------------------------
-- VERSION RESOLUTION
--------------------------------------------------------------------------------

nextWeightsVersion :: [WeightsMeta] -> Version
nextWeightsVersion [] =
  initialVersion
nextWeightsVersion metas =
  let lastRun = metaRunName (last metas)
      -- expects "weights-X-Y-Z.txt"
      verStr =
        takeWhile (/= '.')
        (drop (length "weights-") lastRun)
      [a,b,c] = map read (split '-' verStr)
  in nextVersion (Version a b c)

-- small helper
split :: Char -> String -> [String]
split _ [] = []
split d s =
  let (h,t) = break (== d) s
  in h : case t of
           []      -> []
           (_:xs)  -> split d xs

--------------------------------------------------------------------------------
-- WEIGHTS COMMIT
--------------------------------------------------------------------------------

commitWeights :: Weights -> Double -> IO FilePath
commitWeights weights accuracy = do
  -- ensure directory exists
  createDirectoryIfMissing True weightsDir

  metas <- loadWeightsMeta

  let version = nextWeightsVersion metas
      fileName = "weights-" ++ versionToString version ++ ".txt"
      path = weightsDir ++ "/" ++ fileName
      
  -- write weights atomically
  let tmp = path ++ ".tmp"
  writeFile tmp (show weights)
  renameFile tmp path

  -- update metadata
  let newMeta = WeightsMeta
        { metaRunName = fileName
        , metaAccuracy = accuracy
        }

  saveWeightsMeta (metas ++ [newMeta])

  putStrLn ("Committed weights: " ++ fileName)

  pure path


--------------------------------------------------------------------------------
-- INPUTS COMMIT
--------------------------------------------------------------------------------

commitInputs :: [Sample] -> String -> IO FilePath
commitInputs samples note = do
  createDirectoryIfMissing True inputsDir

  metas <- loadInputsMeta

  let version =
        case metas of
          [] -> initialVersion
          _  ->
            let lastRun = metaInputsName (last metas)
                verStr =
                  takeWhile (/= '.')
                  (drop (length "inputs-") lastRun)
                [a,b,c] = map read (split '-' verStr)
            in nextVersion (Version a b c)

      fileName = "inputs-" ++ versionToString version ++ ".txt"
      path     = inputsDir ++ "/" ++ fileName

  -- write atomically
  let tmp = path ++ ".tmp"
      linesOut =
        [ unwords (map show [x1, x2, y])
        | ([x1, x2], y) <- samples
        ]

  writeFile tmp (unlines linesOut)
  renameFile tmp path

  -- 🔐 hash committed artifact
  hash <- hashFile path

  let newMeta = InputsMeta
        { metaInputsName = fileName
        , metaInputsHash = hash
        , metaNote       = note
        }

  saveInputsMeta (metas ++ [newMeta])

  putStrLn ("Committed inputs: " ++ fileName)
  putStrLn ("Inputs hash: " ++ hash)

  pure path


--------------------------------------------------------------------------------
-- HASHING
--------------------------------------------------------------------------------

hashBytes :: BL.ByteString -> String
hashBytes bs =
  let digest = hashlazy bs :: Crypto.Hash.Digest SHA256
  in BSC.unpack (convertToBase Base16 digest)

hashFile :: FilePath -> IO String
hashFile path = do
  bs <- BL.readFile path
  pure (hashBytes bs)

--------------------------------------------------------------------------------
-- MAIN
--------------------------------------------------------------------------------

main :: IO ()
main = do
  putStrLn "HML – Training XOR (Resumable)"

  ------------------------------------------------------------------
  -- Ensure inputs are versioned
  ------------------------------------------------------------------
  createDirectoryIfMissing True inputsDir

  inputMetas <- loadInputsMeta

  case inputMetas of
    [] -> do
      putStrLn "No input artifacts found. Bootstrapping inputs..."
      samples <- loadSamples inputsFile
      _ <- commitInputs samples "Initial inputs"
      pure ()
    _ -> do
      let lastInputs = metaInputsName (last inputMetas)
          path       = inputsDir ++ "/" ++ lastInputs
      putStrLn ("Loading input artifact: " ++ lastInputs)
      samples <- loadSamples path
      saveInputs inputsFile samples

  ------------------------------------------------------------------
  -- 🔥 Permutation happens BEFORE training
  ------------------------------------------------------------------
  runPermutationEngine

  ------------------------------------------------------------------
  -- Load runtime inputs
  ------------------------------------------------------------------
  samples <- loadSamples inputsFile

  ------------------------------------------------------------------
  -- Load or init weights
  ------------------------------------------------------------------
  weights0 <- loadOrInitWeights

  ------------------------------------------------------------------
  -- Train
  ------------------------------------------------------------------
  let trained = train 2000 weights0 samples

  ------------------------------------------------------------------
  -- Commit weights
  ------------------------------------------------------------------
  _ <- commitWeights trained 0.60

  ------------------------------------------------------------------
  -- Report
  ------------------------------------------------------------------
  putStrLn "\nUpdated weights:"
  print trained

  putStrLn "\nPredictions:"
  mapM_
    (\(inp, y) ->
      putStrLn
        ( show inp
        ++ " -> "
        ++ show (forwardW trained inp)
        ++ " (expected "
        ++ show y
        ++ ")"
        )
    )
    samples

